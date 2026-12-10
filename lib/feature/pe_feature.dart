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
import 'package:dan_xi/repository/fdu/pe_repository.dart';
import 'package:dan_xi/util/noticing.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/widget/feature_item/feature_progress_indicator.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

class PEFeature extends Feature {
  List<ExerciseObject>? _exercises;
  int? get totalSessions {
    final counts = _exercises?.whereType<ExerciseItem>().map((e) => e.times).whereType<int>();
    return counts == null || counts.isEmpty ? null : counts.reduce((a, b) => a + b);
  }

  Future<void> _loadExercises() async {
    status = const ConnectionConnecting();
    try {
      _exercises = await FudanPERepository.getInstance().loadExerciseRecords();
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
      _exercises = null;
      loadRequest = _loadExercises();
    }
  }

  @override
  String get mainTitle => S.of(context!).pe_exercises;

  @override
  String get subTitle {
    switch (status) {
      case ConnectionNone():
      case ConnectionConnecting():
        return S.of(context!).loading;
      case ConnectionDone():
        if (_exercises!.isEmpty) {
          return S.of(context!).no_data;
        } else {
          // 1 Morning, 2 Must-do, 3 Select-do
          List<int> exerciseCategory = [0, 0, 0];
          for (var element in _exercises!) {
            switch (element) {
              case ExerciseItem():
                switch (element.title) {
                  case '早操':
                    exerciseCategory[0] += element.times!;
                    break;
                  case '课外活动':
                    exerciseCategory[2] += element.times!;
                    break;
                  case '晚锻炼':
                    exerciseCategory[2] += element.times!;
                    break;
                  case '夜跑':
                    exerciseCategory[1] += element.times!;
                    break;
                  case '仰卧起坐':
                    exerciseCategory[1] += element.times!;
                    break;
                  case '引体向上':
                    exerciseCategory[1] += element.times!;
                    break;
                  case '中长跑':
                    exerciseCategory[1] += element.times!;
                    break;
                  case '立定跳远':
                    exerciseCategory[1] += element.times!;
                    break;
                  case '周末上午':
                    exerciseCategory[2] += element.times!;
                    break;
                  case '加章1':
                    exerciseCategory[0] += element.times!;
                    break;
                  case '加章2':
                    exerciseCategory[1] += element.times!;
                    break;
                  case '加章3':
                    exerciseCategory[2] += element.times!;
                    break;
                }
                break;
              case ExerciseRecord():
                break;
            }
          }
          return "早锻: ${exerciseCategory[0]} 必锻: ${exerciseCategory[1]} 选锻: ${exerciseCategory[2]}";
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
      ? const Icon(Icons.wb_sunny)
      : const Icon(CupertinoIcons.sun_max);

  void refreshData() {
    status = const ConnectionNone();
    notifyUpdate();
  }

  @override
  void onTap() {
    if (_exercises != null && _exercises!.isNotEmpty) {
      String body = "";
      for (var element in _exercises!) {
        if (element is ExerciseItem) {
          body += "\n${element.title}: ${element.times}";
        } else if (element is ExerciseRecord) {
          body += "\n${element.title}  ${element.result}";
          body += "  ${element.singleScore}  ${element.comment}";
        }
      }
      Noticing.showModalNotice(context!,
          message: body, title: S.of(context!).pe_exercises);
    } else {
      refreshData();
    }
  }

  @override
  bool get clickable => true;
}
