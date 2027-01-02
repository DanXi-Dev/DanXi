import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:material_ui/material_ui.dart';

class LanguageManager {
  /// Convert the [Language] to language code for [Locale].
  static Locale toLocale(Language language) {
    return switch (language) {
      Language.ENGLISH => const Locale("en"),
      Language.JAPANESE => const Locale("ja"),
      Language.SIMPLIFIED_CHINESE => const Locale.fromSubtags(
        languageCode: "zh",
        countryCode: "CN",
      ),
      Language.TRADITIONAL_CHINESE => const Locale.fromSubtags(
        languageCode: "zh",
        scriptCode: "Hant",
      ),
      _ => const Locale("en"),
    };
  }

  /// Synchronously look up the active [S] instance when [BuildContext] is unavailable.
  static S currentL10n() {
    final Locale locale = toLocale(SettingsProvider.getInstance().language);
    return lookupS(
      basicLocaleListResolution([locale], S.supportedLocales),
    );
  }
}
