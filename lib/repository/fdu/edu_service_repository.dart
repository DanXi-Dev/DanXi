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

import 'dart:convert';

import 'package:beautiful_soup_dart/beautiful_soup.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/repository/base_repository.dart';
import 'package:dan_xi/repository/fdu/time_table_repository.dart';
import 'package:dan_xi/util/public_extension_methods.dart';
import 'package:dan_xi/util/type_requires.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';

import 'neo_login_tool.dart';

class EduServiceRepository extends BaseRepositoryWithDio {
  static String getSemesterCourseTableUrl(String semesterId) =>
      'https://fdjwgl.fudan.edu.cn/student/for-std/course-table/semester/$semesterId/print-data';

  static String getExamArrangeUrl(String studentId) =>
      'https://fdjwgl.fudan.edu.cn/student/for-std/exam-arrange/info/$studentId';

  static String getGradeSheetSemesterIndexUrl(String studentId) =>
      'https://fdjwgl.fudan.edu.cn/student/for-std/grade/sheet/semester-index/$studentId';

  static String getGradeSheetUrl(String studentId, String semester) =>
      'https://fdjwgl.fudan.edu.cn/student/for-std/grade/sheet/info/$studentId?semester=$semester';

  static String getMyGpaSearchIndexUrl(String studentId) =>
      'https://fdjwgl.fudan.edu.cn/student/for-std/grade/my-gpa/search-index/$studentId';

  static String getMyGpaSearchUrl(
    String studentId,
    String grade,
    String dept,
  ) =>
      'https://fdjwgl.fudan.edu.cn/student/for-std/grade/my-gpa/search?studentAssoc=$studentId&grade=$grade&departmentAssoc=$dept&majorAssoc=';

  @override
  String get linkHost => "fudan.edu.cn";

  EduServiceRepository._();

  static final _instance = EduServiceRepository._();

  factory EduServiceRepository.getInstance() => _instance;

  /// Load all semesters and their start dates, etc.
  ///
  /// Returns a [SemesterBundle].
  Future<SemesterBundle> loadSemesterBundle() =>
      TimeTableRepository.getInstance().loadSemestersForTimeTable();

  /// Get student ID from course table API
  Future<String> loadStudentId(String defaultSemesterId) async {
    final options = RequestOptions(
      method: "GET",
      path: getSemesterCourseTableUrl(defaultSemesterId),
    );
    return FudanSession.request(options, (res) {
      final Map<String, dynamic> data = require(
        res.data,
        () => FudanApiException(options.uri.toString()),
      );
      final List<dynamic> vms = require(
        data["studentTableVms"],
        () => FudanApiException(jsonEncode(data)),
      );
      final Map<String, dynamic> vm = require(
        vms[0],
        () => FudanApiException(jsonEncode(vms)),
      );
      // Intentionally typed as int to fail fast if backend changes the schema.
      // If it was `final int = vm["id"].toString;`, it would be hard to catch
      // the bug.
      final int idInt = require(
        vm["id"],
        () => FudanApiException(jsonEncode(vm)),
      );
      final id = idInt.toString();
      return id;
    });
  }

  Future<List<Exam>> loadExamList(String studentId) async {
    final options = RequestOptions(
      method: "GET",
      path: getExamArrangeUrl(studentId),
    );
    return await FudanSession.request(options, (res) {
      final String data = require(
        res.data,
        () => FudanApiException(options.uri.toString()),
      );
      final soup = BeautifulSoup(data);
      final elements = soup.findAll("table.exam-table tbody tr:not(.tr-empty)");

      final exams = elements
          .map((element) => element.findAll("td"))
          .where((cells) => cells.length >= 4)
          .map((cells) => Exam.fromJwglHtml(cells))
          .toList(growable: false);

      return exams;
    });
  }

  /// Load all semesters listed on the grade sheet, including semesters without
  /// course-table entries (e.g. summer semesters with recognized credits).
  Future<List<SemesterInfo>> loadGradeSemesters(String studentId) async {
    final options = RequestOptions(
      method: "GET",
      path: getGradeSheetSemesterIndexUrl(studentId),
    );
    return FudanSession.request(options, (res) {
      final String data = require(
        res.data,
        () => FudanApiException(options.uri.toString()),
      );
      final soup = BeautifulSoup(data);
      return soup
          .findAll("select#semester option[value]")
          .map((element) {
            try {
              return SemesterInfo.fromLessonSearchElement(element);
            } on FudanApiException {
              return null;
            }
          })
          .nonNulls
          .toList(growable: false);
    });
  }

  Future<List<ExamScore>> loadExamScoreList(
    String studentId,
    String semesterId,
  ) async {
    final options = RequestOptions(
      method: "GET",
      path: getGradeSheetUrl(studentId, semesterId),
    );
    return FudanSession.request(options, (res) {
      final Map<String, dynamic> data = require(
        res.data,
        () => FudanApiException(options.uri.toString()),
      );
      final Map<String, dynamic> semesterId2StudentGrades = require(
        data["semesterId2studentGrades"],
        () => FudanApiException(jsonEncode(data)),
      );
      final List<dynamic> grades = require(
        semesterId2StudentGrades[semesterId] ?? const [],
        () => FudanApiException(jsonEncode(semesterId2StudentGrades)),
      );

      return grades
          .whereType<Map<String, dynamic>>()
          .map((grade) => ExamScore.fromJwglJson(grade))
          .toList(growable: false);
    });
  }

  Future<List<GpaListItem>> loadGpaList(String studentId) async {
    final searchIndexOptions = RequestOptions(
      method: "GET",
      path: getMyGpaSearchIndexUrl(studentId),
    );
    final (gradeYear, deptAssoc) = await FudanSession.request(
      searchIndexOptions,
      (res) {
        final String data = require(
          res.data,
          () => FudanApiException(searchIndexOptions.uri.toString()),
        );
        final soup = BeautifulSoup(data);
        final gradeYearElement = requireNotNull(
          soup.find("input[name=\"grade\"]"),
          () => FudanApiException(data),
        );
        final gradeYear = requireNotNull(
          gradeYearElement.attributes["value"],
          () => FudanApiException(gradeYearElement.outerHtml),
        );
        final deptAssocElement = requireNotNull(
          soup.find("input[name=\"departmentAssoc\"]"),
          () => FudanApiException(data),
        );
        final deptAssoc = requireNotNull(
          deptAssocElement.attributes["value"],
          () => FudanApiException(deptAssocElement.outerHtml),
        );

        return (gradeYear, deptAssoc);
      },
    );

    // get department GPA ranks
    final searchOptions = RequestOptions(
      method: "GET",
      path: getMyGpaSearchUrl(studentId, gradeYear, deptAssoc),
    );
    return FudanSession.request(searchOptions, (res) {
      final Map<String, dynamic> data = require(
        res.data,
        () => FudanApiException(searchOptions.uri.toString()),
      );
      final List<dynamic> ranks = require(
        data["data"],
        () => FudanApiException(jsonEncode(data)),
      );

      final gpaListItems = ranks
          .whereType<Map<String, dynamic>>()
          .map((rank) => GpaListItem.fromJwglJson(rank))
          .toList(growable: false);

      return gpaListItems;
    });
  }

  /// JSON-Like Text: {aaaa:"asdasd"}
  /// Real JSON Text: {"aaaa":"asdasd"}
  ///
  /// Add a pair of quote on the both sides of every key.
  /// This requires that no quote is included in the key or value. Or the result will be
  /// abnormal.
  String _normalizeJson(String jsonLikeText) {
    String result = "";
    bool inQuote = false;
    bool inKey = false;
    for (String char in jsonLikeText.runes.map(
      (rune) => String.fromCharCode(rune),
    )) {
      if (char == '"') {
        inQuote = !inQuote;
      } else if (char.isAlpha() || char.isNumber()) {
        if (!inQuote && !inKey) {
          result += '"';
          inKey = true;
        }
      } else {
        if (inKey) {
          result += '"';
          inKey = false;
        }
      }
      result += char;
    }
    return result;
  }
}

enum SemesterSeason {
  AUTUMN,
  SPRING,
  SUMMER,
  WINTER;

  int get code => index + 1;

  String getDisplayedName(BuildContext context) {
    return switch (this) {
      AUTUMN => S.of(context).season_autumn,
      SPRING => S.of(context).season_spring,
      SUMMER => S.of(context).season_summer,
      WINTER => S.of(context).season_winter,
    };
  }
}

class SemesterInfo {
  final String semesterId;
  final String schoolYear;
  final SemesterSeason season;

  final DateTime? startDate;
  final DateTime? endDate;

  SemesterInfo(this.semesterId, this.schoolYear, this.season,
      {this.startDate, this.endDate});

  /// Example:
  ///
  /// {
  //    "startDate" : "2026-03-01",
  //    "endDate" : "2026-07-04",
  //    "name" : "2025-2026学年2学期",
  //    "id" : 505
  //  }
  factory SemesterInfo.fromCourseTableJson(Map<String, dynamic> json) {
    final int idInt = require(
      json["id"],
      () => FudanApiException(jsonEncode(json)),
    );
    final id = idInt.toString();
    final String name = require(
      json["name"],
      () => FudanApiException(jsonEncode(json)),
    );
    final (schoolYearNullable, seasonNullable) = _parseYearAndSeason(name);
    final schoolYear = requireNotNull(
      schoolYearNullable,
      () => FudanApiException(name),
    );
    final season = requireNotNull(
      seasonNullable,
      () => FudanApiException(name),
    );
    return SemesterInfo(
      id,
      schoolYear,
      season,
      startDate: DateTime.tryParse(json['startDate'] ?? ''),
      endDate: DateTime.tryParse(json['endDate'] ?? ''),
    );
  }

  factory SemesterInfo.fromLessonSearchElement(Bs4Element element) {
    final attrDataValue = requireNotNull(
      element.getAttrValue("value"),
      () => FudanApiException(element.outerHtml),
    );
    final int idInt = require(
      int.tryParse(attrDataValue),
      () => FudanApiException(attrDataValue),
    );
    final id = idInt.toString();
    final name = requireNotNull(
      element.text,
      () => FudanApiException(element.outerHtml),
    );
    final (schoolYearNullable, seasonNullable) = _parseYearAndSeason(name);
    final schoolYear = requireNotNull(
      schoolYearNullable,
      () => FudanApiException(name),
    );
    final season = requireNotNull(
      seasonNullable,
      () => FudanApiException(name),
    );
    return SemesterInfo(id, schoolYear, season);
  }

  static final _nameRegex = RegExp(
    "\\D*(\\d{4}-\\d{4})\\D+(\\d+|autumn|fall|秋|一|上|spring|春|二|下|summer|夏|暑|三|winter|冬|寒|四)\\D*",
    caseSensitive: false,
  );

  static SemesterSeason? _normalizeSeason(String seasonRaw) {
    final seasonInt = int.tryParse(seasonRaw);
    if (seasonInt != null) {
      return SemesterSeason.values.elementAtOrNull(seasonInt - 1);
    }
    return switch (seasonRaw.toLowerCase()) {
      "autumn" || "fall" || "秋" || "一" || "上" => SemesterSeason.AUTUMN,
      "spring" || "春" || "二" || "下" => SemesterSeason.SPRING,
      "summer" || "夏" || "暑" || "三" => SemesterSeason.SUMMER,
      "winter" || "冬" || "寒" || "四" => SemesterSeason.WINTER,
      _ => null,
    };
  }

  static (String?, SemesterSeason?) _parseYearAndSeason(String name) {
    final nameMatch = _nameRegex.firstMatch(name);
    if (nameMatch == null) {
      return (null, null);
    }
    final schoolYear = nameMatch.group(1);
    final seasonRaw = nameMatch.group(2);
    if (seasonRaw == null) {
      return (schoolYear, null);
    }
    final season = _normalizeSeason(seasonRaw);
    return (schoolYear, season);
  }

  /// Exam dates include both the first and last day of the semester.
  bool matchesExamDate(String value) {
    final date = DateTime.tryParse(value);
    if (date == null || startDate == null || endDate == null) return false;
    return !date.isBefore(startDate!) && !date.isAfter(endDate!);
  }

  String get calendarYear {
    final yearParts = schoolYear.split("-");
    if (yearParts.length < 2) {
      throw FudanApiException(schoolYear);
    }
    return switch (season) {
      SemesterSeason.AUTUMN => yearParts[0],
      SemesterSeason.SPRING ||
      SemesterSeason.SUMMER ||
      SemesterSeason.WINTER => yearParts[1],
    };
  }
}

class Exam {
  final String id;
  final String name;
  final String type;
  final String date;
  final String time;
  final String location;
  final String testCategory;
  final String note;

  Exam(
    this.id,
    this.name,
    this.type,
    this.date,
    this.time,
    this.location,
    this.testCategory,
    this.note,
  );

  /// Parses a 4-column `<tr>` from `fdjwgl` exam-arrange HTML:
  /// - `cells[0]`: course name, course ID, optional `（category）`, and `span.tag-span` exam type
  /// - `cells[1]`: `<div class="time">` containing `YYYY-MM-DD HH:mm[~HH:mm]`
  /// - `cells[2]`: venue spans (campus, building, room, seat)
  /// - `cells[3]`: exam note
  factory Exam.fromJwglHtml(List<Bs4Element> cells) {
    final course = cells[0].findAll('span');
    // Optional exam category (e.g. "（闭卷）"); absent rows fall through to ''.
    final category = course.length > 2 ? course[2].text.trim() : '';
    final time = cells[1].find('div.time')?.text.trimAndNormalizeWhitespace();
    final parts = time?.split(' ') ?? const <String>[];
    final venue = cells[2].findAll('span');

    return Exam(
      course.length > 1 ? course[1].text.trim() : '', // course ID
      course.isNotEmpty ? course.first.text.trim() : '', // course name
      cells[0].find('span.tag-span')?.text.trim() ?? '', // exam type (e.g. 期末/期中)
      parts.isNotEmpty ? parts.first : '', // exam date
      parts.length > 1 ? parts[1] : '', // exam time or range
      venue.length > 2 ? venue[2].text.trim() : '', // classroom
      category.startsWith('（') && category.endsWith('）')
          ? category.substring(1, category.length - 1).trim()
          : '', // test category
      cells[3].text.trimAndNormalizeWhitespace(), // note
    );
  }
}

class ExamScore {
  final String id;
  final String name;
  final String type;
  final String level;
  final String? score;

  ExamScore(this.id, this.name, this.type, this.level, this.score);

  factory ExamScore.fromJwglJson(Map<String, dynamic> json) {
    // It can be null too.
    final String? lessonCode = json["lessonCode"];
    final String? courseCode = json["courseCode"];
    // We are not sure whether these fields can be null, so we try as more
    // fields as we could get.
    final String? courseName = json["courseName"];
    final String? courseNameEn = json["courseNameEn"];
    final String? courseModuleTypeName = json["courseModuleTypeName"];
    final String? courseType = json["courseType"];
    final String? gaGrade = json["gaGrade"];
    // PNP courses have no GP.
    final num? gp = json["gp"];
    return ExamScore(
      (lessonCode?.isNotEmpty == true ? lessonCode : courseCode) ?? '',
      (courseName?.isNotEmpty == true ? courseName : courseNameEn) ?? '',
      (courseModuleTypeName?.isNotEmpty == true
              ? courseModuleTypeName
              : courseType) ??
          '',
      gaGrade ?? '',
      gp?.toString(),
    );
  }

  /// NOTE: Result's [type] is year + semester(e.g. "2020-2021 2"),
  /// and [id] doesn't contain the last 2 digits.
  /// [score] could be int, float, or null.
  /// Example:
  ///
  ///{
  ///  "draw": 2,
  ///  "recordsTotal": 51,
  ///  "recordsFiltered": 51,
  ///  "data": [
  ///    ["PTSS110058", "2022-2023", "2022-2023学年1学期", "形势与政策I", 0.5, "P", 0],
  ///    ["GEMH10013", "2022-2023", "2022-2023学年1学期", "心理健康与大学生活", 1, "P", null],
  ///    ["GEPE10054", "2023-2024", "2023-2024学年2学期", "游泳（二）", 1, "C+", 2.4],
  ///    ["CSEC20004", "2023-2024", "2023-2024学年2学期", "逆向工程原理", 3, "A", 4]
  ///  ]
  ///};
  factory ExamScore.fromDataCenterHtml(List<dynamic> json) {
    final String? id = json[0];
    final String? year = json[1];
    final String? yearAndSeason = json[2];
    final String? name = json[3];
    final String? level = json[5];
    final num? scoreNum = json[6];
    final examScore = ExamScore(
      id.toString(),
      name.toString(),
      (yearAndSeason ?? year).toString(),
      level.toString(),
      scoreNum?.toString() ?? "",
    );
    return examScore;
  }

  /// Parse from graduate student score JSON.
  ///
  /// Expected JSON format:
  /// ```json
  /// {
  ///     "KCMC": "Course Name",
  ///     "KCDM": "Course Code",
  ///     "XF": 2.0,
  ///     "KCLBMC": "Course Type",
  ///     "CJ": "A",
  ///     "JDZ": 4.0
  /// }
  /// ```
  factory ExamScore.fromGraduateJson(Map<String, dynamic> json) {
    final String id = json['KCDM']?.toString() ?? '';
    final String name = json['KCMC']?.toString() ?? '';
    final String type = json['KCLBMC']?.toString() ?? '';
    final String level = json['CJ']?.toString() ?? '';
    final num? gpa = json['JDZ'];

    return ExamScore(
      id,
      name,
      type,
      level,
      gpa?.toString(),
    );
  }
}

class GpaListItem {
  final String name;
  final String id;
  final String year;
  final String major;
  final String college;
  final String gpa;
  final String credits;
  final String rank;

  GpaListItem(
    this.name,
    this.id,
    this.gpa,
    this.credits,
    this.rank,
    this.year,
    this.major,
    this.college,
  );

  factory GpaListItem.fromJwglJson(Map<String, dynamic> json) {
    /// Example:
    /// {
    //    id: null,
    //    code: ****, // The 11-digit student ID
    //    name: ****,
    //    grade: 2022,
    //    major: 计算机科学与技术,
    //    department: 计算与智能创新学院,
    //    gpa: 3.96,
    //    credit: 130,
    //    ranking: 1
    //  }
    final String? name = json["name"];
    final String? code = json["code"];
    final num? gpa = json["gpa"];
    // Some courses have credit of 0.5.
    final num? credit = json["credit"];
    final int? ranking = json["ranking"];
    final String? grade = json["grade"];
    final String? major = json["major"];
    final String? department = json["department"];
    final item = GpaListItem(
      name.toString(),
      code.toString(),
      gpa.toString(),
      credit.toString(),
      ranking.toString(),
      grade.toString(),
      major.toString(),
      department.toString(),
    );
    return item;
  }
}

class SemesterNoExamException implements Exception {}

class ClickTooFastException implements Exception {}

class FudanApiException implements Exception {
  String message;

  FudanApiException([this.message = ""]);

  @override
  String toString() => message;
}
