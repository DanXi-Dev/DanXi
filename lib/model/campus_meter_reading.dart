import 'dart:convert';
import 'package:dan_xi/util/shared_preferences.dart';

enum CampusMeter {
  balance('campus_board_balance'),
  power('campus_board_power');

  const CampusMeter(this.key);
  final String key;
}

class CampusMeterReading {
  const CampusMeterReading(this.value, this.time);
  final String value;
  final DateTime time;

  static CampusMeterReading? read(
    XSharedPreferences? prefs,
    CampusMeter meter,
    String? owner,
  ) {
    if (prefs == null || owner == null) return null;
    final raw = prefs.getString(meter.key);
    if (raw == null) return null;
    try {
      final data = jsonDecode(raw);
      if (data is! Map || data['owner'] != owner || data['value'] is! String)
        return null;
      final time = DateTime.tryParse(data['time']?.toString() ?? '');
      return time == null ? null : CampusMeterReading(data['value'], time);
    } on FormatException {
      return null;
    }
  }

  Future<void> save(
    XSharedPreferences? prefs,
    CampusMeter meter,
    String? owner,
  ) async {
    if (owner == null ||
        prefs?.getString('id') != owner ||
        num.tryParse(value) == null)
      return;
    await prefs!.setString(
      meter.key,
      jsonEncode({
        'owner': owner,
        'value': value,
        'time': time.toIso8601String(),
      }),
    );
  }
}
