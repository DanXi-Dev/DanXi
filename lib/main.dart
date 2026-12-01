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

import 'package:dan_xi/platform/harmony/harmony_loading.dart';
import 'package:dan_xi/platform/harmony/harmony_consent.dart';
import 'package:dan_xi/platform/harmony/harmony_platform.dart';
import 'dart:async';
import 'dart:ui';

import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/feature/feature_map.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/page/danke/course_group_detail.dart';
import 'package:dan_xi/page/danke/course_review_editor.dart';
import 'package:dan_xi/page/dashboard/aao_notices.dart';
import 'package:dan_xi/page/dashboard/announcement_notices.dart';
import 'package:dan_xi/page/dashboard/bus.dart';
import 'package:dan_xi/page/dashboard/card_detail.dart';
import 'package:dan_xi/page/dashboard/card_traffic.dart';
import 'package:dan_xi/page/dashboard/dashboard_reorder.dart';
import 'package:dan_xi/page/dashboard/empty_classroom_detail.dart';
import 'package:dan_xi/page/dashboard/exam_detail.dart';
import 'package:dan_xi/page/dashboard/gpa_table.dart';
import 'package:dan_xi/page/forum/admin_operation.dart';
import 'package:dan_xi/page/forum/hole_detail.dart';
import 'package:dan_xi/page/forum/hole_editor.dart';
import 'package:dan_xi/page/forum/hole_login.dart';
import 'package:dan_xi/platform/harmony/harmony_design.dart';
import 'package:dan_xi/page/forum/hole_messages.dart';
import 'package:dan_xi/page/forum/hole_reports.dart';
import 'package:dan_xi/page/forum/hole_search.dart';
import 'package:dan_xi/page/forum/hole_tags.dart';
import 'package:dan_xi/page/forum/image_viewer.dart';
import 'package:dan_xi/page/forum/text_selector.dart';
import 'package:dan_xi/page/home_page.dart';
import 'package:dan_xi/page/settings/diagnostic_console.dart';
import 'package:dan_xi/page/settings/hidden_tags_preference.dart';
import 'package:dan_xi/page/settings/open_source_license.dart';
import 'package:dan_xi/page/subpage_forum.dart';
import 'package:dan_xi/provider/forum_provider.dart';
import 'package:dan_xi/provider/language_manager.dart';
import 'package:dan_xi/provider/notification_provider.dart';
import 'package:dan_xi/page/subpage_settings.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/provider/state_provider.dart';
import 'package:dan_xi/repository/fdu/neo_login_tool.dart';
import 'package:dan_xi/util/browser_util.dart';
import 'package:dan_xi/util/io/dio_utils.dart';
import 'package:dan_xi/util/lazy_future.dart';
import 'package:dan_xi/util/master_detail_view.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/util/screen_proxy.dart';
import 'package:dan_xi/widget/libraries/dynamic_theme.dart';
import 'package:dan_xi/widget/libraries/error_page_widget.dart';
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'package:dan_xi/platform/harmony/harmony_sheet.dart';
import 'package:device_identity/device_identity.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_fgbg/flutter_fgbg.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_phoenix/flutter_phoenix.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart' as riverpod;
import 'package:material_color_generator/material_color_generator.dart';
import 'package:provider/provider.dart';
import 'package:xiao_mi_push_plugin/xiao_mi_push_plugin.dart';

/// The main entry of the whole app.
/// Do some initial work here.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (PlatformX.isHarmonyOS) {
    PaintingBinding.instance.imageCache.maximumSizeBytes = 48 << 20;
    runApp(const _HarmonyLaunch());
    return;
  }

  await _initializeDanxi();
  runApp(riverpod.ProviderScope(child: const DanxiApp()));
}

Future<void> _initializeDanxi() async {
  // Keep WebView2 data in a writable per-user directory on Windows. The same
  // environment is shared by the 2FA browser and its CookieManager.
  await BrowserUtil.initializeWebViewEnvironment();

  // Init Mi push Service.
  if (PlatformX.isAndroid) {
    XiaoMiPushPlugin.init(
        appId: "2882303761519940685", appKey: "5821994071685");
  }

  // Init Feature registration.
  //
  // Feature map is a map that contains all the features in the home screen.
  //
  // If you want to add a new feature, refer to "Note: A Checklist After
  // Creating a New [Feature]" in `feature/base_feature.dart`
  //
  // A detailed example of a feature can be found in
  // `feature/dorm_electricity_feature.dart`. This file contains extensive
  // comments which would be helpful for you to get started.
  FeatureMap.registerAllFeatures();

  // Init ScreenProxy. It is a proxy class for [ScreenBrightness] to make it
  // work on all platforms.
  // We need to adjust the screen brightness when showing tht Fudan QR Code.
  unawaited(LazyFuture.pack(ScreenProxy.init()));

  // Init SettingsProvider. SettingsProvider is a singleton class that stores
  // all the settings of the app.
  final settings = SettingsProvider.getInstance();
  if (PlatformX.isHarmonyOS) unawaited(HarmonySymbols.load());
  await settings.init();
  if (PlatformX.isHarmonyOS) {
    StateProvider.isLoggedIn.value = settings.isLoggedIn;
  }

  // Restore persisted session cookies before any network requests.
  // This must run after SettingsProvider.init() because it depends on
  // XSharedPreferences being initialized.
  await FudanSession.initSession();
  settings.addListener(() {
    DioUtils.applyProxyToAllTracked(settings.proxy);
  });

  if (!PlatformX.isHarmonyOS) {
    await _loadTagSuggestionAvailability();
  }

  if (PlatformX.isAndroid) {
    await DeviceIdentity.register();
  }
}

Future<void> _loadTagSuggestionAvailability() async {
  final settings = SettingsProvider.getInstance();
  settings.tagSuggestionAvailable = await settings.isTagSuggestionAvailable();
}

class _HarmonyLaunch extends StatefulWidget {
  const _HarmonyLaunch();

  @override
  State<_HarmonyLaunch> createState() => _HarmonyLaunchState();
}

class _HarmonyLaunchState extends State<_HarmonyLaunch> {
  late Future<bool> _initialization = _initializeIfAccepted();

  Future<bool> _initializeIfAccepted() async {
    final acceptedRevision = await HarmonyPlatform.readPrivacyConsentRevision();
    if (acceptedRevision != HarmonyConsentPage.policyRevision) return false;
    await _initializeDanxi();
    return true;
  }

  void _restartInitialization() => setState(() {
    _initialization = _initializeIfAccepted();
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _initialization,
      builder: (context, ready) {
        if (ready.connectionState == ConnectionState.done && ready.data == true) {
          return riverpod.ProviderScope(child: const DanxiApp.harmony());
        }
        if (ready.connectionState != ConnectionState.done) {
          final brightness = MediaQuery.platformBrightnessOf(context);
          final background = brightness == Brightness.dark
              ? const Color(0xFF101113) : const Color(0xFFF2F3F5);
          return Directionality(
            textDirection: TextDirection.ltr,
            child: ColoredBox(color: background, child: Stack(
              alignment: Alignment.center, fit: StackFit.expand,
              children: [
                Center(child: Image.asset('assets/graphics/danxi_launch.png',
                    width: 72, height: 72, semanticLabel: '旦挞 DanXi')),
                Center(child: Transform.translate(offset: const Offset(0, 74),
                  child: DanxiLoading(
                      useNative: false,
                      color: HarmonyDesign.linkBlue(brightness),
                      semanticsLabel: switch (WidgetsBinding.instance.platformDispatcher.locale.languageCode) {
                        'zh' => '正在加载', 'ja' => '読み込み中', _ => 'Loading',
                      }))),
              ],
            )),
          );
        }
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: HarmonyDesign.apply(
            ThemeData.light(), brand: HarmonyDesign.actionBlue,
          ),
          darkTheme: HarmonyDesign.apply(
            ThemeData.dark(), brand: HarmonyDesign.linkBlue(Brightness.dark),
          ),
          supportedLocales: S.delegate.supportedLocales,
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: !ready.hasError
              ? HarmonyConsentPage(onAccepted: _restartInitialization)
              : Scaffold(
            body: SafeArea(
              child: Builder(builder: (context) {
                final strings = S.of(context);
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Image.asset('assets/graphics/danxi_launch.png',
                          width: 72, height: 72),
                        const SizedBox(height: 24),
                        Text(strings.harmony_startup_failed),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _restartInitialization,
                          child: Text(strings.retry),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ),
          ),
        );
      },
    );
  }
}

class TouchMouseScrollBehavior extends MaterialScrollBehavior {
  // Override dragDevices to enable scrolling with mouse & stylus
  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.unknown,
        // etc.
      };
}

/// ## Note: A Checklist After Creating a New Page
///
/// [TextSelectorPage] is a simple example of what a typical page in DanXi looks like.
/// Also, you can have a look at [AAONoticesList] if looking for something a bit advanced.
///
/// 1. Register it in [DanxiApp.routes] below, with the same syntax.
/// 2. Call [smartNavigatorPush] to navigate to the page.
///
class DanxiApp extends StatelessWidget {
  /// Routes to every pages.
  /// Every route record is a function that returns a [Widget]. After registering
  //  the route, you can call [smartNavigatorPush] to navigate to the page.
  static final Map<String, Function> routes = {
    // @w568w(2024-07-01): if the placeholder is a ColoredBox with color alpha 255,
    // the app will be half black screen and half white screen, displaying nothing on Linux.
    // Why?
    '/placeholder': (context, {arguments}) => ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor.withAlpha(254)),
    '/home': (context, {arguments}) => const HomePage(),
    '/settings': (context, {arguments}) => const SettingsPage(),
    '/diagnose': (context, {arguments}) =>
        DiagnosticConsole(arguments: arguments),
    '/bbs/reports': (context, {arguments}) =>
        BBSReportDetail(arguments: arguments),
    '/card/detail': (context, {arguments}) =>
        CardDetailPage(arguments: arguments),
    '/card/crowdData': (context, {arguments}) =>
        CardCrowdData(arguments: arguments),
    '/room/detail': (context, {arguments}) =>
        const EmptyClassroomDetailPage(),
    '/bbs/postDetail': (context, {arguments}) =>
        BBSPostDetail(arguments: arguments),
    '/notice/aao/list': (context, {arguments}) =>
        AAONoticesList(arguments: arguments),
    '/about/openLicense': (context, {arguments}) =>
        OpenSourceLicenseList(arguments: arguments),
    '/announcement/list': (context, {arguments}) =>
        AnnouncementList(arguments: arguments),
    '/exam/detail': (context, {arguments}) => ExamList(arguments: arguments),
    '/dashboard/reorder': (context, {arguments}) =>
        DashboardReorderPage(arguments: arguments),
    '/bbs/discussions': (context, {arguments}) =>
        ForumSubpage(arguments: arguments),
    '/bbs/tags': (context, {arguments}) => BBSTagsPage(arguments: arguments),
    '/bbs/fullScreenEditor': (context, {arguments}) =>
        BBSEditorPage(arguments: arguments),
    '/image/detail': (context, {arguments}) =>
        ImageViewerPage(arguments: arguments),
    '/text/detail': (context, {arguments}) =>
        TextSelectorPage(arguments: arguments),
    '/exam/gpa': (context, {arguments}) => GpaTablePage(arguments: arguments),
    '/bus/detail': (context, {arguments}) => BusPage(arguments: arguments),
    '/bbs/tags/blocklist': (context, {arguments}) =>
        BBSHiddenTagsPreferencePage(arguments: arguments),
    '/bbs/admin': (context, {arguments}) =>
        AdminOperationPage(arguments: arguments),
    '/bbs/login': (context, {arguments}) => HoleLoginPage(arguments: arguments),
    '/bbs/messages': (context, {arguments}) =>
        OTMessagesPage(arguments: arguments),
    '/bbs/search': (context, {arguments}) => OTSearchPage(arguments: arguments),
    '/danke/courseDetail': (context, {arguments}) =>
        CourseGroupDetail(arguments: arguments),
    '/danke/fullScreenEditor': (context, {arguments}) =>
        CourseReviewEditorPage(arguments: arguments)
  };

  const DanxiApp({super.key}) : useHarmonyDesign = false;
  const DanxiApp.harmony({super.key}) : useHarmonyDesign = true;
  final bool useHarmonyDesign;

  Route<dynamic>? _route(BuildContext context, RouteSettings settings) {
    if (useHarmonyDesign && settings.name == '/settings') {
      return HarmonySheetRoute<dynamic>(settings: settings,
        label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
        builder: (sheet) => HarmonySheetNavigator(home: const SettingsPage(), routes: (s) => _route(sheet, s)));
    }
    final builder = routes[settings.name];
    return builder == null ? null : platformPageRoute(context: context,
      builder: (c) => builder(c, arguments: settings.arguments), settings: settings);
  }

  Widget errorBuilder(FlutterErrorDetails details) => Builder(
      builder: (context) =>
          ErrorPageWidget.buildWidget(context, details.exception));

  /// For every Flutter widget class, you need to override the build() method.
  /// The build() method returns a [Widget] that will be displayed on the screen.
  @override
  Widget build(BuildContext context) {
    // We use [GlobalKey] to get the navigator state of the root navigator.
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

    // Replace the global error widget with a simple Text.
    if (!kDebugMode) ErrorWidget.builder = errorBuilder;

    // We use [PlatformProvider] to make the app adapt to different platforms.
    // For example, on Android, it will use Material Design, while on iOS, it
    // will use Cupertino Design.
    //
    // You may find [PlatformX] in `lib/util/platform_universal.dart` useful to
    // get the current platform.
    Widget mainApp = PlatformProvider(
      initialPlatform: useHarmonyDesign ? TargetPlatform.android : null,

      // [DynamicThemeController] enables the app to change between dark/light
      // theme without restart on iOS.
      builder: (BuildContext context) {
        final (swatch, hasCustomColor) = context.select<SettingsProvider, (int, bool)>((settings) =>
            (settings.primarySwatch, settings.preferences?.containsKey(SettingsProvider.KEY_PRIMARY_SWATCH_V2) ?? false));
        final manualPrimarySwatch = generateMaterialColor(color: Color(swatch));
        final brand = hasCustomColor ? Color(swatch) : null;
        final followSystemPalette = context.select<SettingsProvider, bool>((s) => s.followSystemPalette);
        final language = context.select<SettingsProvider, Language>((s) => s.language);
        final appearance = context.select<SettingsProvider, ThemeType>((s) => s.themeType);
        bool isPlatformCupertino = PlatformX.isCupertino(context);

        return DynamicColorBuilder(
          builder: (lightDynamic, darkDynamic) {
            // Determine if dynamic colors should be used
            bool useSystemPalette = PlatformX.isAndroid && followSystemPalette;
            
            ThemeData lightThemeConfig;
            ThemeData darkThemeConfig;
            
            MaterialColor lightThemeSwatch;
            MaterialColor darkThemeSwatch;

            if (useSystemPalette && lightDynamic != null && darkDynamic != null) {

              lightThemeSwatch = generateMaterialColor(color: lightDynamic.primary);
              darkThemeSwatch = generateMaterialColor(color: darkDynamic.primary);
            } else {
              lightThemeSwatch = manualPrimarySwatch;
              darkThemeSwatch = manualPrimarySwatch;
            }

            lightThemeConfig = Constant.lightTheme(isPlatformCupertino, lightThemeSwatch);
            darkThemeConfig = Constant.darkTheme(isPlatformCupertino, darkThemeSwatch);
            if (useHarmonyDesign) {
              lightThemeConfig = HarmonyDesign.apply(lightThemeConfig, brand: brand);
              darkThemeConfig = HarmonyDesign.apply(darkThemeConfig, brand: brand);
            }

            return DynamicThemeController(
              lightTheme: lightThemeConfig,
              darkTheme: darkThemeConfig,
              child: Material(
                child: PlatformApp(
                  // Remember? We have just defined this scroll behavior class above
                  // to enable scrolling with mouse & stylus.
                  scrollBehavior: useHarmonyDesign
                      ? TouchMouseScrollBehavior().copyWith(overscroll: false)
                      : TouchMouseScrollBehavior(),
                  debugShowCheckedModeBanner: false,
                  // Fix cupertino UI text color issue by override text color
                  cupertino: (context, _) => CupertinoAppData(
                      theme: CupertinoThemeData(
                          brightness: appearance.getBrightness(),
                          textTheme: CupertinoTextThemeData(
                              textStyle: TextStyle(
                                  color: (Theme.of(context).brightness == Brightness.dark // Use current theme brightness
                                      ? Colors.white
                                      : Colors.black)
                              )))),
                  material: (context, _) => MaterialAppData(
                    // Pass the ThemeData determined by DynamicThemeController
                    theme: Theme.of(context),
                  ),
                  // Configure i18n delegates.
                  localizationsDelegates: const [
                    // [S] is a generated class that contains all the strings in the
                    // app for l10n.
                    S.delegate,
                    GlobalMaterialLocalizations.delegate,
                    GlobalWidgetsLocalizations.delegate,
                    GlobalCupertinoLocalizations.delegate
                  ],
                  locale: LanguageManager.toLocale(language),
                  supportedLocales: S.delegate.supportedLocales,
                  onUnknownRoute: (settings) => throw AssertionError(
                      "ERROR: onUnknownRoute() has been called inside the root navigator.\nDevelopers are not supposed to push on this Navigator. There should be something wrong in the code."),
                  home: ThemedSystemOverlay(
                    child: PlatformMasterDetailApp(
                      allowDetailPane: PlatformX.isHarmonyOS
                          ? StateProvider.isLoggedIn
                          : null,
                      // Configure the page route behaviour of the whole app.
                      onGenerateRoute: (settings) => _route(navigatorKey.currentContext ?? context, settings),
                      navigatorKey: navigatorKey,
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    if (PlatformX.isAndroid || PlatformX.isIOS) {
      // Wrap mainApp with [FGBGNotifier] to listen to ForeGround / BackGround events.
      mainApp = FGBGNotifier(
          onEvent: (FGBGType value) {
            switch (value) {
              case FGBGType.foreground:
                StateProvider.isForeground = true;
                break;
              case FGBGType.background:
                StateProvider.isForeground = false;
                break;
            }
          },
          child: mainApp);
    }

    // Init FDUHoleProvider. This object provides some global states about
    // FDUHole such as the current division and the json web token.
    var fduHoleProvider = ForumProvider();
    // Init ForumRepository with the provider. This is the api implementations of the forum.
    ForumProvider.init(fduHoleProvider);

    // Wrap the whole app with [Phoenix] to enable fast reload. When user
    // logouts the Fudan UIS account, the whole app will be reloaded.
    //
    // You can call FlutterApp.restartApp() to refresh the app.
    return Phoenix(
      // Wrap the app with a global state management provider. As the name
      // suggests, it groups multiple providers.
      child: MultiProvider(providers: [
        ChangeNotifierProvider.value(value: SettingsProvider.getInstance()),
        ChangeNotifierProvider(create: (_) => NotificationProvider()),
        ChangeNotifierProvider.value(value: fduHoleProvider)
      ], child: mainApp),
    );
  }
}
