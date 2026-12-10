import 'package:dan_xi/main.dart';
import 'package:dan_xi/page/login_page.dart';
import 'package:dan_xi/platform/harmony/harmony_design.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/util/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart' as riverpod;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final savedColor in <Color?>[null, const Color(0xFF7041AB)]) {
    final condition = savedColor == null ? 'default color' : 'saved accent';
    testWidgets('Harmony app opens with $condition and updates its live theme', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(dispatcher.clearPlatformBrightnessTestValue);

      SharedPreferences.setMockInitialValues({});
      XSharedPreferences.resetForTesting();
      const secure = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        secure,
        (call) async => call.method == 'read' ? '0123456789abcdef' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(secure, null));
      final prefs = (await tester.runAsync(XSharedPreferences.getInstance))!;
      final settings = SettingsProvider.getInstance()..preferences = prefs;
      if (savedColor != null) {
        await prefs.setInt(
          SettingsProvider.KEY_PRIMARY_SWATCH_V2,
          savedColor.toARGB32(),
        );
      }

      // Use the actual signed-out screen while isolating the home route's services.
      final home = DanxiApp.routes['/home']!;
      DanxiApp.routes['/home'] = (BuildContext context, {Object? arguments}) =>
          const LoginPage(useHarmonyDesign: true);
      addTearDown(() => DanxiApp.routes['/home'] = home);
      await tester.pumpWidget(
        const riverpod.ProviderScope(child: DanxiApp.harmony()),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final header = find.byType(HarmonyLoginHeader);
      expect(header, findsOneWidget);
      ThemeData theme() => Theme.of(tester.element(header));
      if (savedColor != null) expect(theme().colorScheme.primary, savedColor);

      const newColor = Color(0xFF137564);
      settings.setPrimarySwatch(newColor.toARGB32());
      await tester.pumpAndSettle();
      expect(theme().colorScheme.primary, newColor);
      dispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(theme().brightness, Brightness.dark);
      expect(tester.takeException(), isNull);
    });
  }
}
