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
import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;

import 'package:app_links/app_links.dart';
import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/common/pubspec.yaml.g.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/announcement.dart';
import 'package:dan_xi/model/forum/hole.dart';
import 'package:dan_xi/model/person.dart';
import 'package:dan_xi/page/login_page.dart';
import 'package:dan_xi/platform/harmony/harmony_platform.dart';
import 'package:dan_xi/platform/harmony/harmony_chrome.dart';
import 'package:dan_xi/platform/harmony/harmony_design.dart';
import 'package:dan_xi/page/platform_subpage.dart';
import 'package:dan_xi/page/subpage_danke.dart';
import 'package:dan_xi/page/subpage_dashboard.dart';
import 'package:dan_xi/page/subpage_forum.dart';
import 'package:dan_xi/page/subpage_timetable.dart';
import 'package:dan_xi/provider/forum_provider.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/provider/state_provider.dart';
import 'package:dan_xi/repository/app/announcement_repository.dart';
import 'package:dan_xi/repository/fdu/uis_login_tool.dart' as uis;
import 'package:dan_xi/repository/fdu/neo_login_tool.dart' as neo;
import 'package:dan_xi/repository/forum/forum_repository.dart';
import 'package:dan_xi/test/test.dart';
import 'package:dan_xi/util/browser_util.dart';
import 'package:dan_xi/util/flutter_app.dart';
import 'package:dan_xi/util/master_detail_view.dart';
import 'package:dan_xi/util/noticing.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/util/public_extension_methods.dart';
import 'package:dan_xi/util/stream_listener.dart';
import 'package:dan_xi/util/watermark.dart';
import 'package:dan_xi/util/haptic_feedback_util.dart';
import 'package:dan_xi/widget/dialogs/login_dialog.dart';
import 'package:dan_xi/widget/dialogs/qr_code_dialog.dart';
import 'package:dan_xi/widget/forum/post_render.dart';
import 'package:dan_xi/widget/forum/render/render_impl.dart';
import 'package:dan_xi/widget/libraries/error_page_widget.dart';
import 'package:dan_xi/widget/libraries/linkify_x.dart';
import 'package:dan_xi/widget/libraries/platform_nav_bar_m3.dart';
import 'package:dio5_log/overlay_draggable_button.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:dan_xi/platform/harmony/harmony_dialogs.dart';
import 'package:dan_xi/platform/harmony/harmony_scroll.dart';
import 'package:lazy_load_indexed_stack/lazy_load_indexed_stack.dart';
import 'package:provider/provider.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:quick_actions/quick_actions.dart';
import 'package:receive_intent/receive_intent.dart' as ri;
import 'package:no_screenshot/no_screenshot.dart';
import 'package:no_screenshot/screenshot_snapshot.dart';
import 'package:xiao_mi_push_plugin/entity/mi_push_command_message_entity.dart';
import 'package:xiao_mi_push_plugin/entity/mi_push_message_entity.dart';
import 'package:xiao_mi_push_plugin/xiao_mi_push_plugin.dart';
import 'package:xiao_mi_push_plugin/xiao_mi_push_plugin_listener.dart';

const forumChannel = MethodChannel('fduhole');

void sendFduholeTokenToWatch(String? token) {
  forumChannel.invokeMethod("send_token", token);
}

GlobalKey<NavigatorState> detailNavigatorKey = GlobalKey();
GlobalKey<ForumSubpageState> forumPageKey = GlobalKey();
GlobalKey<DankeSubPageState> dankePageKey = GlobalKey();
GlobalKey<HomeSubpageState> dashboardPageKey = GlobalKey();
GlobalKey<TimetableSubPageState> timetablePageKey = GlobalKey();
const QuickActions quickActions = QuickActions();

/// The main page of Danta.
/// It is a container for [PlatformSubpage].
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  HomePageState createState() => HomePageState();
}

class HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final NoScreenshot _noScreenshot = NoScreenshot.instance;
  StreamSubscription<ScreenshotSnapshot>? _screenshotSubscription;
  Timer? _forumInboxTimer;
  StreamSubscription<void>? _harmonyCaptureSubscription;
  StreamSubscription<void>? _harmonyPushSubscription;

  /// Listener to the failure of logging in caused by different reasons.
  ///
  /// Open up a dialog to request user to log in manually in the browser.
  final StateStreamListener<dynamic> _captchaSubscription =
      StateStreamListener();
  final StateStreamListener<dynamic> _credentialsInvalidSubscription =
      StateStreamListener();
  final StateStreamListener<dynamic> _enhancedAuthSubscription =
      StateStreamListener();

  /// Listener to Android Activity intents.
  final StateStreamListener<ri.Intent?> _receivedIntentSubscription =
      StateStreamListener();

  /// Listener to the url scheme.
  /// debounced to avoid duplicated events.
  final StateStreamListener<Uri?> _uniLinksSubscription =
      StateStreamListener();

  /// If we need to send the QR code to iWatch now.
  ///
  /// When notified [watchActivated], we should send it after [StateProvider.personInfo] is loaded.
  bool _needSendToWatch = false;

  /// Whether the error dialog is shown.
  /// If a dialog has been shown, we will not show a duplicated one.
  /// See [_dealWithCaptchaNeededException]
  bool _isErrorDialogShown = false;

  /// Whether the 2FA dialog is shown.
  /// See [_dealWithEnhancedAuth]
  bool _is2FADialogShown = false;

  /// The tab page index.
  final ValueNotifier<int> _pageIndex = ValueNotifier(0);
  bool _openTimetableAfterLogin = false;
  final _visitedHarmonyTabs = <Type>{};
  final _harmonyTabContent = <Type, Widget>{};
  DateTime? _lastHarmonyTabTap;

  /// List of all of the subpages. They will be displayed as tab pages.
  List<PlatformSubpage<dynamic>> _subpage = [];

  /// Force app to rebuild all of subpages.
  ///
  /// It's usually called when user changes his account.
  void _rebuildPage() {
    _lastRefreshTime = DateTime.now();
    PersonInfo? info = StateProvider.personInfo.value;
    _subpage = [
      // Don't show Dashboard in visitor mode
      if (info != null)
        HomeSubpage(key: dashboardPageKey),
      if (!SettingsProvider.getInstance().hideHole)
        ForumSubpage(key: forumPageKey),
      DankeSubPage(key: dankePageKey),
      // Don't show Timetable in visitor mode
      if (info != null)
        TimetableSubPage(key: timetablePageKey),
    ];
    if (_pageIndex.value >= _subpage.length) _pageIndex.value = 0;
    _harmonyTabContent.clear();
    _visitedHarmonyTabs..clear()..add(_subpage[_pageIndex.value].runtimeType);
    _lastHarmonyTabTap = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    StateProvider.isLoggedIn.removeListener(_loginListener);
    _captchaSubscription.cancel();
    _credentialsInvalidSubscription.cancel();
    _enhancedAuthSubscription.cancel();
    _receivedIntentSubscription.cancel();
    _uniLinksSubscription.cancel();
    _screenshotSubscription?.cancel();
    _forumInboxTimer?.cancel();
    _harmonyCaptureSubscription?.cancel();
    _harmonyPushSubscription?.cancel();
    _pageIndex.dispose();
    if (!PlatformX.isHarmonyOS) {
      _noScreenshot.stopScreenshotListening();
      _noScreenshot.stopScreenRecordingListening();
    }
    super.dispose();
  }

  /// Deal with login issue described at [CaptchaNeededException].
  void _dealWithCaptchaNeededException() {
    // If we have shown a dialog, do not pop up another.
    if (_isErrorDialogShown) {
      return;
    }
    _isErrorDialogShown = true;
    showPlatformDialog(
        barrierDismissible: false,
        context: context,
        builder: (context) => PlatformAlertDialog(
              title: Text(S.of(context).fatal_error),
              content: Text(S.of(context).login_issue_1),
              actions: [
                if (!LoginDialog.dialogShown)
                  PlatformDialogAction(
                    child: Text(S.of(context).retry),
                    onPressed: () {
                      _isErrorDialogShown = false;
                      Navigator.of(context).pop();
                      FlutterApp.restartApp(context);
                    },
                  ),
                if (!LoginDialog.dialogShown)
                  PlatformDialogAction(
                    child: Text(S.of(context).re_login),
                    onPressed: () {
                      _isErrorDialogShown = false;
                      Navigator.of(context).pop();
                      _dealWithCredentialsInvalidException();
                    },
                  )
                else
                  PlatformDialogAction(
                    child: Text(S.of(context).cancel),
                    onPressed: () {
                      _isErrorDialogShown = false;
                      Navigator.of(context).pop();
                    },
                  ),
                PlatformDialogAction(
                  child: Text(S.of(context).login_issue_1_action),
                  onPressed: () =>
                      BrowserUtil.openUrl(Constant.UIS_URL, context),
                ),
              ],
            ));
  }

  /// Deal with login issue described at [CredentialsInvalidException].
  Future<void> _dealWithCredentialsInvalidException() async {
    if (!LoginDialog.dialogShown) {
      // In case that [_preferences] is still not initialized.
      final cleared = PersonInfo.removeFromSharedPreferences(
          SettingsProvider.getInstance().preferences!);
      if (PlatformX.isHarmonyOS) {
        await cleared;
        if (mounted) await FlutterApp.restartApp(context);
      } else {
        unawaited(FlutterApp.restartApp(context));
      }
    }
  }

  /// Deal with enhanced authentication (2FA) requirement from id.fudan.edu.cn.
  ///
  /// Opens an in-app browser where the user can complete the second
  /// authentication step (e.g. SMS verification). Credentials are auto-filled.
  /// A waiting dialog is shown while the browser is open.
  Future<void> _dealWithEnhancedAuth(
      neo.EnhancedAuthenticationRequiredException e) async {
    if (_is2FADialogShown) return;
    _is2FADialogShown = true;

    // Stage 1: Explanation dialog telling the user why 2FA is needed
    final shouldContinue = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        final title = Text(S.of(context).enhanced_auth_title);
        final content = Text(S.of(context).enhanced_auth_description);
        final actions = [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(S.of(context).cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(S.of(context).enhanced_auth_continue),
          ),
        ];
        return PlatformX.isHarmonyOS
            ? PlatformAlertDialog(title: title, content: content, actions: actions)
            : AlertDialog(title: title, content: content, actions: actions);
      },
    );
    if (shouldContinue != true) {
      neo.FudanSession.fail2FA(
          Exception('User declined 2FA'), StackTrace.current);
      _is2FADialogShown = false;
      return;
    }

    // Stage 2: Waiting dialog while the browser is open
    if (!mounted) {
      if (PlatformX.isHarmonyOS) {
        neo.FudanSession.fail2FA(
            StateError('Authentication view was closed'), StackTrace.current);
      }
      _is2FADialogShown = false;
      return;
    }
    bool waitingDialogOpen = !PlatformX.isHarmonyOS;
    if (waitingDialogOpen) {
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AlertDialog(
          content: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 16),
              Expanded(child: Text(S.of(context).enhanced_auth_waiting)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                waitingDialogOpen = false;
                neo.FudanSession.fail2FA(
                    Exception('User cancelled authentication'),
                    StackTrace.current);
                Navigator.of(context, rootNavigator: true).pop();
              },
              child: Text(S.of(context).cancel),
            ),
          ],
        ),
      );
    }

    try {
      final browserEntry = PlatformX.isHarmonyOS ? e.browserEntry : e.loginUrl;
      if (browserEntry == null) {
        final error = StateError('Missing browser sign-in entry');
        neo.FudanSession.fail2FA(error, StackTrace.current);
        throw error;
      }
      await BrowserUtil.openForAuthentication(
          browserEntry.toString(), e.targetHost, context);
    } catch (_) {
      // Stage 3: Failure notice if the user closes the browser early or cancels
      if (mounted) {
        Noticing.showNotice(context, S.of(context).enhanced_auth_cancelled);
      }
    } finally {
      if (mounted && waitingDialogOpen) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      _is2FADialogShown = false;
    }
  }

  /// Deal with bmob error (e.g. unable to obtain data in [AnnouncementRepository]).
  void _dealWithBmobError() {
    showPlatformDialog(
        context: context,
        builder: (BuildContext context) => PlatformAlertDialog(
              title: Text(S.of(context).fatal_error),
              content: Text(S.of(context).login_issue_2),
              actions: <Widget>[
                PlatformDialogAction(
                    child: PlatformText(S.of(context).retry),
                    onPressed: () {
                      Navigator.pop(context);
                      _loadDataFromGithubRepo();
                    }),
                PlatformDialogAction(
                    child: PlatformText(S.of(context).skip),
                    onPressed: () => Navigator.pop(context)),
              ],
            ));
  }

  void _loadDataFromGithubRepo() {
    AnnouncementRepository.getInstance().loadAnnouncements().then((value) {
      _loadUpdate().then(
          (value) => _loadAnnouncement().catchError((ignored) {}),
          onError: (ignored) {});
      _loadUserAgent().catchError((ignored) {});
      _loadCelebration().catchError((ignored, st) {});
    }, onError: (e) {
      if (mounted && !PlatformX.isHarmonyOS) _dealWithBmobError();
    });
  }

  DateTime? _lastRefreshTime;

  @override
  void didHaveMemoryPressure() {
    super.didHaveMemoryPressure();
    ForumRepository.getInstance().reduceFloorCache();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (PlatformX.isHarmonyOS) {
      StateProvider.isForeground = state == AppLifecycleState.resumed;
      if (state == AppLifecycleState.resumed) {
        _startForumInbox();
      } else {
        _forumInboxTimer?.cancel();
      }
    }
    switch (state) {
      case AppLifecycleState.resumed:
        if (HarmonyPlatform.pushEnabled) _refreshHarmonyPush();
        // After the app returns from the background,
        // refresh the homepage if it hasn't been refreshed for 30 minutes
        // to keep the data up-to-date.
        if (_lastRefreshTime != null &&
            DateTime.now()
                    .difference(_lastRefreshTime!)
                    .compareTo(const Duration(minutes: 30)) >
                0) {
          _lastRefreshTime = DateTime.now();
          dashboardPageKey.currentState?.triggerRebuildFeatures();
        }
        break;
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
        final saving = neo.FudanSession.forceSaveCookies();
        unawaited(PlatformX.isHarmonyOS ? saving.catchError((Object _) {}) : saving);
        break;
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        break;
    }
  }

  Future<void> initSystemTray() async {
    /*
    if (!PlatformX.isWindows) return;
    // We first init the systray menu and then add the menu entries
    await _systemTray.initSystemTray(
        title: 'Danta',
        iconPath: PlatformX.createPlatformFile(
                "${PlatformX.getPathFromFile(Platform.resolvedExecutable)}/data/flutter_assets/assets/graphics/app_icon.ico")
            .path,
        toolTip: "Danta is here~");
    late List<tray.MenuItemBase> showingMenu, hidingMenu;
    showingMenu = [
      tray.MenuItem(
        label: 'Hide',
        onClicked: () {
          appWindow.hide();
          _systemTray.setContextMenu(hidingMenu);
        },
      ),
      tray.MenuSeparator(),
      tray.MenuItem(
        label: 'Exit',
        onClicked: () {
          appWindow.close();
          FlutterApp.exitApp();
        },
      ),
    ];
    hidingMenu = [
      tray.MenuItem(
        label: 'Show',
        onClicked: () {
          appWindow.show();
          _systemTray.setContextMenu(showingMenu);
        },
      ),
      tray.MenuSeparator(),
      tray.MenuItem(
        label: 'Exit',
        onClicked: () {
          appWindow.close();
          FlutterApp.exitApp();
        },
      ),
    ];
    await _systemTray.setContextMenu(showingMenu);
    */
  }

  /// Deal with url_scheme.
  /// https://pub.dev/packages/uni_links
  Future<void> _initUniLinks() async {
    Future<void> dealWithUri(Uri uri) async {
      if (!PlatformX.isHarmonyOS) {
        if (uri.pathSegments.contains('hole')) {
          await jumpToElements('hole', int.parse(uri.pathSegments[1]));
        } else if (uri.pathSegments.contains('floor')) {
          await jumpToElements('floor', int.parse(uri.pathSegments[1]));
        } else {
          throw ArgumentError(S.of(context).invalidUri);
        }
        return;
      }
      if (!mounted) return;
      if (uri.scheme == 'danxi') {
        switch (uri.host) {
          case 'fudan-qr':
            if (StateProvider.personInfo.value != null) {
              await QRHelper.showQRCode(context);
            }
            return;
          case 'timetable':
            if (StateProvider.isLoggedIn.value &&
                StateProvider.personInfo.value != null) {
              navigatorGlobalKey?.currentState?.popUntil((route) => route.isFirst);
              _openTimetable();
            } else {
              _openTimetableAfterLogin = true;
            }
            return;
          case 'messages':
            if (StateProvider.isLoggedIn.value &&
                SettingsProvider.getInstance().forumToken != null) {
              await onTapNotification(context, null, null);
            }
            return;
        }
      }
      final parts = [
        if (uri.scheme == 'danxi' && uri.host.isNotEmpty) uri.host,
        ...uri.pathSegments,
      ];
      final typeIndex = parts.indexWhere((part) => part == 'hole' || part == 'floor');
      final id = typeIndex >= 0 && typeIndex + 1 < parts.length
          ? int.tryParse(parts[typeIndex + 1])
          : null;
      if (id == null || id <= 0) {
        await Noticing.showErrorDialog(context, ArgumentError(S.of(context).invalidUri));
        return;
      }
      await jumpToElements(parts[typeIndex], id);
    }

    // fixme: uni_links *can* handle web, but our web version could have extra path
    // by default (e.g. "DanXi/" in "https://danxi.fduhole.com/DanXi/"), which
    // is recognized as an invalid path by [dealWithUri] now. Improve it later.
    if (PlatformX.isWeb) return;

    final appLinks = AppLinks();
    // The HarmonyOS plugin emits the initial link with the first subscription.
    if (!PlatformX.isHarmonyOS) {
      final initialUri = await appLinks.getInitialLink();
      if (initialUri != null) await dealWithUri(initialUri);
    }

    _uniLinksSubscription.bindOnlyInvalid(
        appLinks.uriLinkStream.listen((Uri? uri) async {
          if (uri != null) await dealWithUri(uri);
        }, onError: (Object error) {
          // Handle exception by warning the user their action did not succeed
          return Noticing.showErrorDialog(context, error);
        }),
        hashCode);
  }

  /// Jump to the specified element e.g. hole, floor.
  Future<void> jumpToElements(
    String element,
    int postId,
  ) async {
    if (!mounted) {
      return;
    }
    // Do a quick initialization and push
    // Throw an error if the user is not logged in
    if (!context.read<ForumProvider>().isUserInitialized) {
      try {
        await ForumRepository.getInstance().initializeRepo();
      } catch (ignored) {}
    }
    try {
      if (element == 'hole') {
        final OTHole hole =
            (await ForumRepository.getInstance().loadHoleById(postId))!;
        if (mounted) {
          smartNavigatorPush(context, "/bbs/postDetail", arguments: {
            "post": hole,
          });
        }
      } else if (element == 'floor') {
        final floor =
            (await ForumRepository.getInstance().loadFloorById(postId))!;
        final OTHole hole = (await ForumRepository.getInstance()
            .loadHoleById(floor.hole_id!))!;
        if (mounted) {
          smartNavigatorPush(context, "/bbs/postDetail", arguments: {
            "post": hole,
            "locate": floor,
          });
        }
      } else {
        throw ArgumentError(S.of(context).elementNotFound);
      }
    } catch (e) {
      if (mounted) Noticing.showErrorDialog(context, e);
    }
  }

  Future<void> _initReceiveIntents() async {
    Future<void> dealWithIntent(ri.Intent? intent) async {
      if (intent?.isNotNull == true) {
        if (intent?.extra?.containsKey("key_message") == true) {
          final keyMessage = intent!.extra!["key_message"];
          final content = keyMessage["content"] as String;
          final payload = jsonDecode(Uri.decodeComponent(content));
          await onTapNotification(context, payload['code'], payload['data']);
        }
      }
    }

    if (!PlatformX.isAndroid) return;
    ri.Intent? intent = await ri.ReceiveIntent.getInitialIntent();
    await dealWithIntent(intent);
    _receivedIntentSubscription.bindOnlyInvalid(
        ri.ReceiveIntent.receivedIntentStream.listen((ri.Intent? intent) {
      dealWithIntent(intent);
    }), hashCode);
  }

  Future<void> onTapNotification(
    BuildContext context,
    String? code,
    Map<String, dynamic>? data,
  ) async {
    if (!context.read<ForumProvider>().isUserInitialized) {
      // Do a quick initialization and push
      try {
        ForumRepository.getInstance().initializeToken();
      } catch (_) {}
    }
    smartNavigatorPush(context, '/bbs/messages',
        forcePushOnMainNavigator: true);
  }

  void _loginListener() {
    _rebuildPage();
    if (_openTimetableAfterLogin &&
        StateProvider.isLoggedIn.value &&
        StateProvider.personInfo.value != null) {
      _openTimetableAfterLogin = false;
      _openTimetable();
    }
    if (PlatformX.isHarmonyOS) {
      PlatformMasterDetailApp.showMainPaneFullWidth(
          context, _subpage[_pageIndex.value] is TimetableSubPage);
    }
    _subpage[_pageIndex.value].onFirstShownAsHomepage(context);
    refreshSelf();
  }

  @override
  void initState() {
    super.initState();

    _loadPersonInfo();
    _rebuildPage();
    _subpage[_pageIndex.value].onFirstShownAsHomepage(context);

    // Refresh the page when account changes.
    StateProvider.isLoggedIn.addListener(_loginListener);

    initSystemTray().catchError((ignored) {});
    WidgetsBinding.instance.addObserver(this);

    _captchaSubscription.bindOnlyInvalid(
        Constant.eventBus
            .on()
            .where((e) =>
                e is uis.CaptchaNeededException ||
                e is neo.CaptchaNeededException)
            .listen((_) => _dealWithCaptchaNeededException()),
        hashCode);
    _credentialsInvalidSubscription.bindOnlyInvalid(
        Constant.eventBus
            .on()
            .where((e) =>
                e is uis.CredentialsInvalidException ||
                e is neo.CredentialsInvalidException)
            .listen((_) => _dealWithCredentialsInvalidException()),
        hashCode);
    _enhancedAuthSubscription.bindOnlyInvalid(
        Constant.eventBus
            .on()
            .where((e) => e is neo.EnhancedAuthenticationRequiredException)
            .listen((e) => _dealWithEnhancedAuth(
                e as neo.EnhancedAuthenticationRequiredException)),
        hashCode);
    _initReceiveIntents();
    _initUniLinks();

    // Load the latest version, announcement & the start date of the following term.
    if (!PlatformX.isHarmonyOS) _loadDataFromGithubRepo();
    // Configure shortcut listeners on Android & iOS.
    if (PlatformX.isAndroid || PlatformX.isIOS) {
      quickActions.initialize((shortcutType) {
        if (shortcutType == 'action_qr_code' &&
            StateProvider.personInfo.value != null) {
          QRHelper.showQRCode(context);
        }
      });
    }
    // Configure watch listeners on iOS.
    if (_needSendToWatch && SettingsProvider.getInstance().forumToken != null) {
      sendFduholeTokenToWatch(
          SettingsProvider.getInstance().forumToken!.access!);
      // Only send once.
      _needSendToWatch = false;
    }
    // Add shortcuts on Android & iOS.
    if (PlatformX.isAndroid || PlatformX.isIOS) {
      quickActions.setShortcutItems(<ShortcutItem>[
        ShortcutItem(
            type: 'action_qr_code',
            localizedTitle: S.current.fudan_qr_code,
            icon: 'ic_launcher'),
      ]);
    }
    forumChannel.setMethodCallHandler((MethodCall call) async {
      switch (call.method) {
        case "launch_from_notification":
          Map<String, dynamic> map =
              Map<String, dynamic>.from(call.arguments['data']);
          // Reconstruct data to restore proper type
          map.updateAll((key, value) {
            try {
              return int.parse(value);
            } catch (ignored) {}
            return value;
          });
          await onTapNotification(context, call.arguments['code'], map);
          break;
        case "upload_apns_token":
          try {
            await ForumRepository.getInstance().updatePushNotificationToken(
                call.arguments["token"],
                await PlatformX.getUniqueDeviceId(),
                PushNotificationServiceType.APNS);
          } catch (e, st) {
            if (mounted) {
              Noticing.showNotice(
                  context,
                  S.of(context).push_notification_reg_failed_des(
                      ErrorPageWidget.generateUserFriendlyDescription(
                          S.of(context), e,
                          stackTrace: st)),
                  title: S.of(context).push_notification_reg_failed);
            }
          }
          break;
        case 'get_token':
          if (SettingsProvider.getInstance().forumToken != null) {
            sendFduholeTokenToWatch(
                SettingsProvider.getInstance().forumToken!.access!);
          } else {
            // Notify that we should send the token to watch later
            _needSendToWatch = true;
          }
          break;
      }
    });
    if (PlatformX.isAndroid) {
      XiaoMiPushPlugin.addListener((type, params) async {
        switch (type) {
          case XiaoMiPushListenerTypeEnum.NotificationMessageClicked:
            if (params is MiPushMessageEntity && params.content != null) {
              Map<String, String> obj = Uri.splitQueryString(params.content!);
              await onTapNotification(
                  context, obj['code'], jsonDecode(obj['data'] ?? ""));
            }
            break;
          case XiaoMiPushListenerTypeEnum.RequirePermissions:
          case XiaoMiPushListenerTypeEnum.ReceivePassThroughMessage:
          case XiaoMiPushListenerTypeEnum.CommandResult:
            break;
          case XiaoMiPushListenerTypeEnum.ReceiveRegisterResult:
            if (params is MiPushCommandMessageEntity &&
                (params.commandArguments?.isNotEmpty ?? false)) {
              String regId = params.commandArguments![0];
              try {
                await ForumRepository.getInstance().updatePushNotificationToken(
                    regId,
                    await PlatformX.getUniqueDeviceId(),
                    PushNotificationServiceType.MIPUSH);
              } catch (e, st) {
                Noticing.showNotice(
                    context,
                    S.of(context).push_notification_reg_failed_des(
                        ErrorPageWidget.generateUserFriendlyDescription(
                            S.of(context), e,
                            stackTrace: st)),
                    title: S.of(context).push_notification_reg_failed);
              }
            }
            break;
          case XiaoMiPushListenerTypeEnum.NotificationMessageArrived:
            break;
        }
      });
    }

    if (PlatformX.isHarmonyOS) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _loadDataFromGithubRepo();
        unawaited(HarmonyPlatform.removeDebugRuntimeFiles());
        if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
          _startForumInbox();
        }
      });
      _harmonyCaptureSubscription = HarmonyPlatform.captureEvents.listen(
        (_) => _warnOnCapture(),
        onError: (Object error) => debugPrint('Screen capture events unavailable'),
      );
      if (HarmonyPlatform.pushEnabled) {
        _harmonyPushSubscription = HarmonyPlatform.pushTokenChanges.listen(
          (_) => _refreshHarmonyPush(),
          onError: (Object _) {},
        );
      }
    } else {
      _screenshotSubscription = _noScreenshot.screenshotStream.listen((snapshot) {
        if (snapshot.wasScreenshotTaken || snapshot.isScreenRecording) {
          unawaited(_warnOnCapture());
        }
      });
      _noScreenshot.startScreenshotListening();
      _noScreenshot.startScreenRecordingListening();
    }
  }

  void _startForumInbox() {
    _forumInboxTimer?.cancel();
    void update() {
      if (mounted && !SettingsProvider.getInstance().hideHole) {
        unawaited(ForumRepository.getInstance().pollHarmonyInbox());
      }
    }
    update();
    _forumInboxTimer = Timer.periodic(const Duration(minutes: 1), (_) => update());
  }

  void _refreshHarmonyPush() {
    unawaited(ForumRepository.getInstance()
        .syncHarmonyPush()
        .catchError((Object _) {}));
  }

  Future<void> _warnOnCapture() async {
    if (mounted &&
        StateProvider.needScreenshotWarning &&
        StateProvider.isForeground &&
        !StateProvider.showingScreenshotWarning) {
      StateProvider.showingScreenshotWarning = true;
      try {
        await showScreenshotWarning(context);
      } finally {
        StateProvider.showingScreenshotWarning = false;
      }
    }
  }

  static dynamic showScreenshotWarning(BuildContext context) =>
      Noticing.showNotice(context, S.of(context).screenshot_warning,
          title: S.of(context).screenshot_warning_title, useSnackBar: false);

  /// Load persistent data (e.g. user name, password, etc.) from the local storage.
  /// Since it does not pop login dialog anymore, it is safe to call it in [initState].
  void _loadPersonInfo() {
    var preferences = SettingsProvider.getInstance().preferences;
    if (PersonInfo.verifySharedPreferences(preferences!)) {
      StateProvider.personInfo.value =
          PersonInfo.fromSharedPreferences(preferences);
      TestLifeCycle.onStart(context);
    }

    final loggedIn = SettingsProvider.getInstance().isLoggedIn;
    if (PlatformX.isHarmonyOS && StateProvider.isLoggedIn.value != loggedIn) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          StateProvider.isLoggedIn.value = SettingsProvider.getInstance().isLoggedIn;
        }
      });
    } else {
      StateProvider.isLoggedIn.value = loggedIn;
    }
  }

  void _openTimetable() {
    final index = _subpage.indexWhere((page) => page is TimetableSubPage);
    if (index >= 0) _selectTab(index);
  }

  void _selectTab(int index) {
    final previousIndex = _pageIndex.value;
    if (index >= _subpage.length) {
      smartNavigatorPush(context, '/settings');
      return;
    }
    final now = DateTime.now();
    final lastTap = _lastHarmonyTabTap;
    if (index == previousIndex) {
      if (!PlatformX.isHarmonyOS || (lastTap != null &&
          now.difference(lastTap) <= kDoubleTapTimeout)) {
        _subpage[index].onDoubleTapOnTab();
        _lastHarmonyTabTap = null;
      } else {
        _lastHarmonyTabTap = now;
      }
      return;
    }
    _lastHarmonyTabTap = null;
    HapticFeedbackUtil.medium();
    final previous = _subpage[previousIndex];
    final selected = _subpage[index];
    previous.onViewStateChanged(context, SubpageViewState.INVISIBLE);
    selected.onViewStateChanged(context, SubpageViewState.VISIBLE);
    if (PlatformX.isHarmonyOS) _visitedHarmonyTabs.add(selected.runtimeType);
    _pageIndex.value = index;
    if (PlatformX.isHarmonyOS) {
      PlatformMasterDetailApp.showMainPaneFullWidth(
          context, selected is TimetableSubPage);
      if (selected is HomeSubpage) {
        dashboardPageKey.currentState?.refreshTodayCourse();
      }
    }
  }

  Widget _buildHarmonyTab(PlatformSubpage<dynamic> page) {
    if (!_visitedHarmonyTabs.contains(page.runtimeType)) {
      return const SizedBox.shrink();
    }
    return _harmonyTabContent.putIfAbsent(
      page.runtimeType,
      () => page is ForumSubpage || page is DankeSubPage
          ? page.withWatermarkRegion()
          : page,
    );
  }

  Widget _buildBody() {
    // Show debug button for [Dio].
    if (PlatformX.isHarmonyOS
        ? SettingsProvider.getInstance().debugMode
        : PlatformX.isDebugMode(SettingsProvider.getInstance().preferences)) {
      showDebugBtn(context, btnSize: 50);
    }

    PersonInfo? info = StateProvider.personInfo.value;

    final items = <BottomNavigationBarItem>[
                // Don't show Dashboard in visitor mode
                if (info != null)
                  BottomNavigationBarItem(
                    icon: PlatformX.isMaterial(context)
                        ? const Icon(Icons.dashboard)
                        : const Icon(CupertinoIcons.square_stack_3d_up_fill),
                    label: S.of(context).dashboard,
                  ),
                if (!SettingsProvider.getInstance().hideHole)
                  BottomNavigationBarItem(
                    icon: PlatformX.isMaterial(context)
                        ? const Icon(Icons.forum)
                        : const Icon(CupertinoIcons.text_bubble),
                    label: S.of(context).forum,
                  ),
                BottomNavigationBarItem(
                  icon: PlatformX.isMaterial(context)
                      ? const Icon(Icons.egg_alt)
                      : const Icon(CupertinoIcons.book),
                  label: S.of(context).curriculum,
                ),
                // Don't show Timetable in visitor mode
                if (info != null)
                  BottomNavigationBarItem(
                    icon: PlatformX.isMaterial(context)
                        ? const Icon(Icons.calendar_today)
                        : const Icon(CupertinoIcons.calendar),
                    label: S.of(context).timetable,
                  ),
                if (info == null)
                  BottomNavigationBarItem(
                    icon: PlatformX.isMaterial(context)
                        ? const Icon(Icons.settings)
                        : const Icon(CupertinoIcons.gear_alt),
                    label: S.of(context).settings,
                  ),
              ];

    if (PlatformX.isHarmonyOS) {
      return PageWithTab(
        openTimetable: _openTimetable,
        child: Scaffold(
          extendBody: true,
          body: ValueListenableBuilder<int>(
            valueListenable: _pageIndex,
            builder: (context, pageIndex, _) => IndexedStack(
              index: pageIndex,
              sizing: StackFit.expand,
              children: [
                for (final (i, page) in _subpage.indexed)
                  TickerMode(
                    key: ValueKey(page.runtimeType),
                    enabled: i == pageIndex,
                    child: _buildHarmonyTab(page),
                  ),
              ],
            ),
          ),
          bottomNavigationBar: ValueListenableBuilder<int>(
            valueListenable: _pageIndex,
            builder: (_, index, _) => _harmonyNavigation(context, items, index),
          ),
        ),
      );
    }

    return MultiProvider(
      providers: [ValueListenableProvider.value(value: _pageIndex)],
      child: PageWithTab(
        openTimetable: _openTimetable,
        child: Consumer<int>(
          builder: (BuildContext context, pageIndex, _) => PlatformScaffold(
            body: LazyLoadIndexedStack(
              index: pageIndex,
              children: _subpage,
            ),

            // 2021-5-19 @w568w:
            // Override the builder to prevent the repeatedly built states on iOS.
            // I don't know why it works...
            cupertinoTabChildBuilder: (_, index) => _subpage[index],
            bottomNavBar: PlatformNavBarM3(
              items: items,
              currentIndex: pageIndex,
              itemChanged: _selectTab,
            ),
          ),
        ),
      ),
    );
  }

  Widget _harmonyNavigation(BuildContext context, List<BottomNavigationBarItem> items, int index) {
    final inset = MediaQuery.viewPaddingOf(context).bottom;
    if (MediaQuery.viewInsetsOf(context).bottom > 0) return const SizedBox.shrink();
    return SizedBox(height: 68 + inset, child: Stack(fit: StackFit.expand, children: [
      const Positioned.fill(
        child: HarmonyBarBackdrop(atTop: false, feather: 26),
      ),
      Padding(padding: EdgeInsets.fromLTRB(12, 4, 12, 8 + inset),
        child: Selector<ForumProvider, int>(selector: (_, forum) => forum.unreadCount,
          builder: (_, count, __) => HarmonySystemTabs(
            items: items, currentIndex: index, onSelected: _selectTab, unreadCount: count,
            fallback: HarmonyNavigation(items: items, currentIndex: index, onSelected: _selectTab, unreadCount: count),
          ))),
    ]));
  }

  @override
  Widget build(BuildContext context) {
    return !StateProvider.isLoggedIn.value || _subpage.isEmpty
        ? LoginPage(useHarmonyDesign: PlatformX.isHarmonyOS)
        : _buildBody();
  }

  Future<void> _loadUpdate() async {
    final UpdateInfo? updateInfo =
        AnnouncementRepository.getInstance().checkVersion();
    if (updateInfo == null) {
      return;
    }

    if (updateInfo.isAfter(Version.parse(PlatformX.isHarmonyOS ? FlutterApp.versionName : Pubspec.version.canonical))) {
      await showPlatformDialog(
          context: context,
          builder: (BuildContext context) => PlatformAlertDialog(
                title: Text(
                  S.of(context).new_update_title,
                ),
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(S.of(context).new_update_description(
                        FlutterApp.versionName,
                        updateInfo.latestVersion ?? "?")),
                    PostRenderWidget(
                      content: "```\n${updateInfo.changeLog}\n```",
                      render: kMarkdownRender,
                      hasBackgroundImage: false,
                    )
                  ],
                ),
                actions: <Widget>[
                  PlatformDialogAction(
                      child: PlatformText(S.of(context).update_now),
                      onPressed: () {
                        Navigator.pop(context);
                        BrowserUtil.openUrl(Constant.updateUrl(), context);
                      }),
                  PlatformDialogAction(
                      child: PlatformText(S.of(context).skip),
                      onPressed: () => Navigator.pop(context)),
                ],
              ));
    }
  }

  Future<void> _loadAnnouncement() async {
    final Announcement? announcement =
        await AnnouncementRepository.getInstance().getLastNewAnnouncement();
    if (announcement != null && mounted) {
      showPlatformDialog(
          context: context,
          builder: (BuildContext context) => PlatformAlertDialog(
                title: Text(
                  S
                      .of(context)
                      .developer_announcement(announcement.createdAt ?? "?"),
                ),
                content: SingleChildScrollView(
                    child: LinkifyX(
                  text: announcement.content!,
                  onOpen: (element) =>
                      BrowserUtil.openUrl(element.url, context),
                )),
                actions: <Widget>[
                  PlatformDialogAction(
                      child: PlatformText(S.of(context).i_see),
                      onPressed: () => Navigator.pop(context)),
                ],
              ));
    }
  }

  Future<void> _loadUserAgent() async {
    String? userAgent;
    try {
      userAgent = AnnouncementRepository.getInstance().getUserAgent();
    } catch (_) {}
    if (userAgent != null) {
      SettingsProvider.getInstance().customUserAgent =
          StateProvider.onlineUserAgent = userAgent;
    }
  }

  Future<void> _loadCelebration() async {
    SettingsProvider.getInstance().celebrationWords =
        AnnouncementRepository.getInstance().getCelebrations() ?? [];
  }
}
