/*
 *     Copyright (C) 2021 DanXi-Dev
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
import 'dart:io';

import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/common/pubspec.yaml.g.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/forum/user.dart';
import 'package:dan_xi/model/person.dart';
import 'package:dan_xi/page/home_page.dart';
import 'package:dan_xi/page/settings/open_source_license.dart';
import 'package:dan_xi/page/subpage_forum.dart';
import 'package:dan_xi/provider/forum_provider.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/provider/state_provider.dart';
import 'package:dan_xi/repository/forum/forum_repository.dart';
import 'package:dan_xi/util/browser_util.dart';
import 'package:dan_xi/util/flutter_app.dart';
import 'package:dan_xi/util/forum/clean_mode_filter.dart';
import 'package:dan_xi/util/io/cache_manager_with_webvpn.dart';
import 'package:dan_xi/util/master_detail_view.dart';
import 'package:dan_xi/util/noticing.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/util/viewport_utils.dart';
import 'package:dan_xi/util/haptic_feedback_util.dart';
import 'package:dan_xi/util/win32/auto_start.dart'
    if (dart.library.html) 'package:dan_xi/util/win32/auto_start_stub.dart';
import 'package:dan_xi/widget/dialogs/swatch_picker_dialog.dart';
import 'package:dan_xi/widget/forum/post_render.dart';
import 'package:dan_xi/widget/forum/render/render_impl.dart';
import 'package:dan_xi/widget/libraries/future_widget.dart';
import 'package:dan_xi/widget/libraries/image_picker_proxy.dart';
import 'package:dan_xi/widget/libraries/material_x.dart';
import 'package:dan_xi/widget/libraries/platform_app_bar_ex.dart';
import 'package:dan_xi/platform/harmony/harmony_controls.dart';
import 'package:dan_xi/platform/harmony/harmony_sheet.dart';
import 'package:dan_xi/platform/harmony/harmony_menu.dart';
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'package:dan_xi/widget/libraries/platform_context_menu.dart';
import 'package:dan_xi/widget/libraries/with_scrollbar.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_email_sender/flutter_email_sender.dart';
import 'package:flutter_layout_grid/flutter_layout_grid.dart';
import 'package:dan_xi/platform/harmony/harmony_dialogs.dart';
import 'package:flutter_progress_dialog/flutter_progress_dialog.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> updateOTUserProfile(BuildContext context) async {
  try {
    await ForumRepository.getInstance().updateUserProfile();
  } catch (e, st) {
    if (context.mounted) {
      Noticing.showErrorDialog(context, e, trace: st);
    }
  }
}

enum _SettingsSection { main, forum, about }

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key}) : section = _SettingsSection.main;
  const SettingsPage._(this.section);
  final _SettingsSection section;

  @override
  State<SettingsPage> createState() => SettingsPageState();
}

class SettingsPageState extends State<SettingsPage> {
  /// All open-source license for the app.
  static const List<LicenseItem> _LICENSE_ITEMS = [
    LicenseItem("asn1lib", LICENSE_BSD, "https://github.com/wstrange/asn1lib"),
    LicenseItem("cached_network_image", LICENSE_MIT,
        "https://github.com/Baseflow/flutter_cached_network_image"),
    LicenseItem(
        "win32", LICENSE_BSD_3_0_CLAUSE, "https://github.com/timsneath/win32"),
    LicenseItem("collection", LICENSE_BSD_3_0_CLAUSE,
        "https://github.com/dart-lang/collection"),
    LicenseItem(
        "meta", LICENSE_BSD_3_0_CLAUSE, "https://github.com/dart-lang/sdk"),
    LicenseItem("flutter_layout_grid", LICENSE_MIT,
        "https://github.com/madewithfelt/flutter_layout_grid"),
    LicenseItem("fluttertoast", LICENSE_MIT,
        "https://github.com/PonnamKarthik/FlutterToast"),
    LicenseItem("markdown", LICENSE_BSD_3_0_CLAUSE,
        "https://github.com/dart-lang/markdown"),
    LicenseItem("flutter_typeahead", LICENSE_BSD_2_0_CLAUSE,
        "https://github.com/AbdulRahmanAlHamali/flutter_typeahead"),
    LicenseItem("flutter_markdown_plus", LICENSE_BSD_3_0_CLAUSE,
        "https://github.com/w568w/flutter_markdown_plus"),
    LicenseItem("image_picker", LICENSE_APACHE_2_0,
        "https://github.com/flutter/plugins/tree/master/packages/image_picker/image_picker"),
    LicenseItem("Kotlin Stdlib Jdk7", LICENSE_APACHE_2_0,
        "https://github.com/JetBrains/kotlin"),
    LicenseItem("auto_size_text", LICENSE_MIT,
        "https://github.com/leisim/auto_size_text"),
    LicenseItem("beautiful_soup_dart", LICENSE_MIT,
        "https://github.com/mzdm/beautiful_soup"),
    LicenseItem("build_runner", LICENSE_BSD,
        "https://github.com/dart-lang/build/tree/master/build_runner"),
    LicenseItem("clipboard", LICENSE_BSD,
        "https://github.com/samuelezedi/flutter_clipboard"),
    LicenseItem("cupertino_icons", LICENSE_MIT,
        "https://github.com/flutter/cupertino_icons"),
    LicenseItem("desktop_window", LICENSE_MIT,
        "https://github.com/mix1009/desktop_window"),
    LicenseItem("dio", LICENSE_MIT, "https://github.com/flutterchina/dio"),
    LicenseItem("dio_cookie_manager", LICENSE_MIT,
        "https://github.com/flutterchina/dio"),
    LicenseItem("dio_redirect_interceptor", LICENSE_MIT,
        "https://github.com/wilinz/dio_redirect_interceptor"),
    LicenseItem("dio_log", LICENSE_APACHE_2_0,
        "https://github.com/flutterplugin/dio_log"),
    LicenseItem("event_bus", LICENSE_MIT,
        "https://github.com/marcojakob/dart-event-bus"),
    LicenseItem("file_picker", LICENSE_MIT,
        "https://github.com/miguelpruivo/plugins_flutter_file_picker"),
    LicenseItem("flutter", LICENSE_BSD_3_0_CLAUSE,
        "https://github.com/flutter/flutter"),
    LicenseItem("flutter_email_sender", LICENSE_APACHE_2_0,
        "https://github.com/sidlatau/flutter_email_sender"),
    LicenseItem("flutter_html", LICENSE_MIT,
        "https://github.com/Sub6Resources/flutter_html"),
    LicenseItem("flutter_inappwebview", LICENSE_APACHE_2_0,
        "https://github.com/pichillilorenzo/flutter_inappwebview"),
    LicenseItem("flutter_math_fork", LICENSE_APACHE_2_0,
        "https://github.com/simpleclub-extended/flutter_math_fork"),
    LicenseItem("flutter_linkify", LICENSE_MIT,
        "https://github.com/Cretezy/flutter_linkify"),
    LicenseItem("flutter_localizations", LICENSE_BSD_3_0_CLAUSE,
        "https://api.flutter.dev/flutter/flutter_localizations/flutter_localizations-library.html"),
    LicenseItem("flutter_phoenix", LICENSE_MIT,
        "https://github.com/mobiten/flutter_phoenix"),
    LicenseItem("flutter_platform_widgets", LICENSE_MIT,
        "https://github.com/stryder-dev/flutter_platform_widgets"),
    LicenseItem("flutter_progress_dialog", LICENSE_APACHE_2_0,
        "https://github.com/wuzhendev/flutter_progress_dialog"),
    LicenseItem("flutter_sfsymbols", LICENSE_APACHE_2_0,
        "https://github.com/virskor/flutter_sfsymbols"),
    LicenseItem("flutter_tagging", LICENSE_BSD,
        "https://github.com/sarbagyastha/flutter_tagging"),
    LicenseItem("flutter_test", LICENSE_BSD_3_0_CLAUSE,
        "https://api.flutter.dev/flutter/flutter_test/flutter_test-library.html"),
    LicenseItem("gallery_saver", LICENSE_APACHE_2_0,
        "https://github.com/CarnegieTechnologies/gallery_saver"),
    LicenseItem("xiao_mi_push_plugin", LICENSE_APACHE_2_0,
        "https://github.com/w568w/FlutterXiaoMiPushPlugin"),
    LicenseItem("http", LICENSE_BSD, "https://github.com/dart-lang/http"),
    LicenseItem(
        "ical", LICENSE_BSD_3_0_CLAUSE, "https://github.com/dartclub/ical"),
    LicenseItem("in_app_review", LICENSE_MIT,
        "https://github.com/britannio/in_app_review"),
    LicenseItem("intl", LICENSE_BSD, "https://github.com/dart-lang/intl"),
    LicenseItem("json_serializable", LICENSE_BSD,
        "https://github.com/google/json_serializable.dart/tree/master/json_serializable"),
    LicenseItem("linkify", LICENSE_MIT, "https://github.com/Cretezy/linkify"),
    LicenseItem("pubspec_generator", LICENSE_MIT,
        "https://github.com/PlugFox/pubspec_generator"),
    LicenseItem(
        "open_file", LICENSE_BSD, "https://github.com/crazecoder/open_file"),
    LicenseItem(
        "package_info", LICENSE_BSD, "https://github.com/flutter/plugins"),
    LicenseItem(
        "path_provider", LICENSE_BSD, "https://github.com/flutter/plugins"),
    LicenseItem("permission_handler", LICENSE_MIT,
        "https://github.com/baseflowit/flutter-permission-handler"),
    LicenseItem("photo_view", LICENSE_MIT,
        "https://github.com/renancaraujo/photo_view"),
    LicenseItem(
        "provider", LICENSE_MIT, "https://github.com/rrousselGit/provider"),
    LicenseItem(
        "qr_flutter", LICENSE_BSD, "https://github.com/theyakka/qr.flutter"),
    LicenseItem(
        "quick_actions", LICENSE_BSD, "https://github.com/flutter/plugins"),
    LicenseItem("screen", LICENSE_MIT,
        "https://github.com/clovisnicolas/flutter_screen"),
    LicenseItem("share", LICENSE_BSD, "https://github.com/flutter/plugins"),
    LicenseItem("shared_preferences", LICENSE_BSD,
        "https://github.com/flutter/plugins"),
    LicenseItem(
        "url_launcher", LICENSE_BSD, "https://github.com/flutter/plugins"),
    LicenseItem("screen_brightness", LICENSE_MIT,
        "https://github.com/aaassseee/screen_brightness"),
    LicenseItem("uuid", LICENSE_MIT, "https://github.com/Daegalus/dart-uuid"),
    LicenseItem("lunar", LICENSE_MIT, "https://github.com/6tail/lunar-flutter"),
    LicenseItem("animated_text_kit", LICENSE_MIT,
        "https://github.com/aagarwal1012/Animated-Text-Kit"),
    LicenseItem("flutter_fgbg", LICENSE_MIT,
        "https://github.com/ajinasokan/flutter_fgbg"),
    LicenseItem("lazy_load_indexed_stack", LICENSE_MIT,
        "https://github.com/okaryo/lazy_load_indexed_stack"),
    LicenseItem("no_screenshot", LICENSE_BSD_3_0_CLAUSE,
        "https://github.com/FlutterPlaza/no_screenshot"),
    LicenseItem("otp", LICENSE_MIT, "https://github.com/Daegalus/dart-otp"),
    LicenseItem(
        "js", LICENSE_BSD_3_0_CLAUSE, "https://github.com/dart-lang/sdk"),
    LicenseItem("device_info_plus", LICENSE_BSD_3_0_CLAUSE,
        "https://github.com/fluttercommunity/plus_plugins/tree/main/packages/device_info_plus"),
    LicenseItem("flex_color_picker", LICENSE_BSD_3_0_CLAUSE,
        "https://github.com/rydmike/flex_color_picker"),
    LicenseItem("material_color_generator", LICENSE_BSD_2_0_CLAUSE,
        "https://github.com/berkanaslan/material-color-generator"),
    LicenseItem("flutter_swiper_view", LICENSE_MIT,
        "https://github.com/feicien/flutter_swiper_view"),
    LicenseItem("mutex", LICENSE_BSD_3_0_CLAUSE,
        "https://github.com/hoylen/dart-mutex"),
    LicenseItem("receive_intent", LICENSE_GPL_3_0,
        "https://github.com/w568w/receive_intent"),
    LicenseItem("flutter_secure_storage", LICENSE_BSD_3_0_CLAUSE,
        "https://github.com/mogol/flutter_secure_storage"),
    LicenseItem("encrypt_shared_preferences", LICENSE_APACHE_2_0,
        "https://github.com/xaldarof/encrypted-shared-preferences"),
    LicenseItem("device_identity", LICENSE_MIT,
        "https://github.com/50431040/device_identity"),
    LicenseItem("tutorial_coach_mark", LICENSE_MIT,
        "https://github.com/RafaelBarbosatec/tutorial_coach_mark"),
    LicenseItem("toml", LICENSE_MIT, "https://github.com/just95/toml.dart"),
    LicenseItem("pub_semver", LICENSE_BSD_3_0_CLAUSE,
        "https://github.com/dart-lang/pub_semver"),
  ];

  String? _clearCacheSubtitle;

  Future<void> _deleteAllDataAndExit() async {
    ProgressFuture progressDialog =
        showDanxiProgressDialog(loadingText: S.of(context).logout, context: context);
    try {
      await ForumRepository.getInstance().logout();
    } finally {
      progressDialog.dismiss(showAnim: false);
      await SettingsProvider.getInstance().preferences?.clear();
      if (mounted) {
        FlutterApp.restartApp(context);
      }
    }
  }

  List<Widget> _buildCampusAreaList(BuildContext menuContext) {
    List<Widget> list = [];
    onTapListener(Campus campus) {
      SettingsProvider.getInstance().campus = campus;
      dashboardPageKey.currentState?.triggerRebuildFeatures();
      setState(() {});
    }

    for (var value in Constant.CAMPUS_VALUES) {
      list.add(PlatformContextMenuItem(
        menuContext: menuContext,
        child: Text(value.displayTitle(menuContext)),
        onPressed: () => onTapListener(value),
      ));
    }
    return list;
  }

  List<Widget> _buildProxyList(BuildContext menuContext) {
    onTapListener(String? proxyUrl) {
      context.read<SettingsProvider>().proxy = proxyUrl;
    }
    List<Widget> list = [
      PlatformContextMenuItem(
        menuContext: menuContext,
        child: Text(S.of(context).proxy_setting_do_not_use),
        onPressed: () => onTapListener(null),
      ),
      PlatformContextMenuItem(
        menuContext: menuContext,
        child: Text(S.of(context).proxy_setting_add_new),
        onPressed: () async {
          String? addr = await Noticing.showInputDialog(
              context,
              S.of(context).proxy_setting_input_title,
              initialText: context.read<SettingsProvider>().proxy,
              hintText: S.of(context).proxy_setting_input_hint);
          if (!context.mounted || addr == null) {
            return; // return if cancelled
          }
          if (addr.isEmpty) {
            addr = null;
          } else {
            final proxies = List<String>.from(context.read<SettingsProvider>().savedProxies);
            if (proxies.contains(addr)) {
              Noticing.showNotice(
                context,
                S.of(context).proxy_setting_already_exists,
              );
            } else {
              context.read<SettingsProvider>().savedProxies = proxies..add(addr);
            }
          }
          onTapListener(addr);
        },
      ),
      PlatformContextMenuItem(
        menuContext: menuContext,
        child: Text(S.of(context).proxy_setting_remove),
        onPressed: () => showPlatformModalSheet(
            context: context,
            builder: (BuildContext sheetContext) =>
                PlatformContextMenu(
                    actions: _buildRemoveProxyList(sheetContext),
                    cancelButton: CupertinoActionSheetAction(
                        child: Text(S.of(sheetContext).cancel),
                        onPressed: () =>
                            Navigator.of(sheetContext).pop()))),
      ),
    ];

    for (final proxyUrl in context.read<SettingsProvider>().savedProxies) {
      list.add(PlatformContextMenuItem(
        menuContext: menuContext,
        child: Text(proxyUrl),
        onPressed: () => onTapListener(proxyUrl),
      ));
    }
    return list;
  }

  List<Widget> _buildRemoveProxyList(BuildContext menuContext) {
    onTapListener(String proxyUrl) {
      final proxies = List<String>.from(context.read<SettingsProvider>().savedProxies);
      context.read<SettingsProvider>().savedProxies = proxies..remove(proxyUrl);
      if (context.read<SettingsProvider>().proxy == proxyUrl) {
        context.read<SettingsProvider>().proxy = null;
      }
    }
    List<Widget> list = [];

    for (final proxyUrl in context.read<SettingsProvider>().savedProxies) {
      list.add(PlatformContextMenuItem(
        menuContext: menuContext,
        child: Text(proxyUrl),
        onPressed: () => onTapListener(proxyUrl),
      ));
    }
    return list;
  }

  List<Widget> _buildFoldBehaviorList(BuildContext menuContext) {
    List<Widget> list = [];
    void onTapListener(FoldBehavior value) {
      context.read<ForumProvider>().userInfo!.config!.show_folded =
          value.internalString();
      updateOTUserProfile(context);
      forumPageKey.currentState?.setState(() {});
      setState(() {});
    }

    for (var value in FoldBehavior.values) {
      list.add(
        PlatformContextMenuItem(
          menuContext: menuContext,
          onPressed: () => onTapListener(value),
          child: Text(value.displayTitle(menuContext)!),
        ),
      );
    }
    return list;
  }

  List<Widget> _buildLanguageList(BuildContext menuContext) {
    List<Widget> list = [];
    onTapListener(Language language) {
      SettingsProvider.getInstance().language = language;
    }

    for (var value in Constant.LANGUAGE_VALUES) {
      list.add(PlatformContextMenuItem(
        menuContext: menuContext,
        child: Text(value.displayTitle(menuContext)),
        onPressed: () => onTapListener(value),
      ));
    }
    return list;
  }

  List<Widget> _buildThemeList(BuildContext menuContext) {
    List<Widget> list = [];
    onTapListener(ThemeType theme) {
      SettingsProvider.getInstance().themeType = theme;
    }

    for (var value in ThemeType.values) {
      list.add(PlatformContextMenuItem(
        menuContext: menuContext,
        child: Text(value.displayTitle(menuContext) ?? "null"),
        onPressed: () => onTapListener(value),
      ));
    }
    return list;
  }

  Widget _group(String title, List<Widget> rows) {
    if (!PlatformX.isHarmonyOS) return Card(child: Column(children: rows));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      HarmonySectionLabel(title),
      HarmonyGroup(indent: 16, children: rows),
    ]);
  }

  Widget _sectionLink(BuildContext context, _SettingsSection section, String title, IconData icon, {String? detail}) =>
    _SettingsRow(leading: Icon(icon), title: Text(title), subtitle: detail == null ? null : Text(detail),
      trailing: const Icon(Icons.chevron_right_rounded, size: 20),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SettingsPage._(section))));

  @override
  Widget build(BuildContext context) {
    final bool supportsDynamicColor = context.read<SettingsProvider>().supportsDynamicColor;
    final strings = S.of(context);
    final section = widget.section;
    if (section != _SettingsSection.main) {
      final forum = section == _SettingsSection.forum;
      return Column(children: [
        HarmonySheetHeader(title: forum ? strings.forum : strings.about,
          back: () => Navigator.of(context).maybePop(), close: () => closeHarmonySheet(context)),
        Expanded(child: ListView(padding: const EdgeInsets.only(bottom: 20),
          children: [forum ? _buildForumSettingsCard(context) : _buildAboutCard(context)])),
      ]);
    }
    final harmony = PlatformX.isHarmonyOS;
    final proxyRow = _SettingsRow(
      choices: _buildProxyList,
      inlineValue: true,
      title: Text(strings.proxy_setting),
      subtitle: Text(context.select<SettingsProvider, String?>((s) => s.proxy) ?? strings.proxy_setting_unset),
      leading: const Icon(Icons.network_ping),
      enabled: !PlatformX.isWeb,
      onTap: () {
        HapticFeedbackUtil.light();
        showPlatformModalSheet(
          context: context,
          builder: (sheet) => PlatformContextMenu(
            actions: _buildProxyList(sheet),
            cancelButton: CupertinoActionSheetAction(
              child: Text(S.of(sheet).cancel),
              onPressed: () => Navigator.of(sheet).pop(),
            ),
          ),
        );
      },
    );
    final list = ListView(
      padding: PlatformX.isHarmonyOS ? const EdgeInsets.only(bottom: 20) : null,
      physics: const AlwaysScrollableScrollPhysics(), children: [
                      //Account Selection
                      _group(strings.harmony_account_campus, [
                          _SettingsRow(
                            title: Text(S.of(context).account),
                            leading: PlatformX.isMaterial(context)
                                ? const Icon(Icons.account_circle)
                                : const Icon(CupertinoIcons.person_circle),
                            subtitle: Text(
                                "${StateProvider.personInfo.value?.name ?? "???"} (${StateProvider.personInfo.value?.id ?? "???"})"),
                            onTap: () {
                              HapticFeedbackUtil.medium();
                              showPlatformDialog(
                                context: context,
                                barrierDismissible: false,
                                builder: (BuildContext context) =>
                                    PlatformAlertDialog(
                                  title: Text(
                                      S.of(context).logout_question_prompt_title),
                                  content:
                                      Text(S.of(context).logout_question_prompt),
                                  actions: [
                                    PlatformDialogAction(
                                      child: Text(S.of(context).cancel),
                                      onPressed: () => Navigator.of(context).pop(),
                                    ),
                                    PlatformDialogAction(
                                        child: Text(
                                          S.of(context).i_see,
                                          style: TextStyle(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .error),
                                        ),
                                        onPressed: () {
                                          HapticFeedbackUtil.heavy();
                                          Navigator.of(context).pop();
                                          _deleteAllDataAndExit();
                                        })
                                  ],
                                ),
                              );
                            },
                          ),

                          // Campus
                          _SettingsRow(
                            choices: _buildCampusAreaList, inlineValue: true, title: Text(S.of(context).default_campus),
                            leading: PlatformX.isMaterial(context)
                                ? const Icon(Icons.location_on)
                                : const Icon(CupertinoIcons.location_fill),
                            subtitle: Text(SettingsProvider.getInstance()
                                .campus
                                .displayTitle(context)),
                            onTap: () {
                              HapticFeedbackUtil.light();
                              showPlatformModalSheet(
                                context: context,
                                builder: (BuildContext sheetContext) =>
                                    PlatformContextMenu(
                                        actions: _buildCampusAreaList(sheetContext),
                                        cancelButton: CupertinoActionSheetAction(
                                                child: Text(S.of(sheetContext).cancel),
                                                onPressed: () =>
                                                    Navigator.of(sheetContext).pop())));
                              },
                          ),
                      ]),
                      _group(strings.harmony_appearance, [
                            _SettingsRow(
                              choices: _buildLanguageList, inlineValue: true, title: Text(S.of(context).default_language),
                              leading: PlatformX.isMaterial(context)
                                  ? const Icon(Icons.language)
                                  : const Icon(CupertinoIcons.globe),
                              subtitle: Text(SettingsProvider.getInstance()
                                  .language
                                  .displayTitle(context)),
                              onTap: () {
                                HapticFeedbackUtil.light();
                                showPlatformModalSheet(
                                  context: context,
                                  builder: (BuildContext sheetContext) =>
                                      PlatformContextMenu(
                                          actions: _buildLanguageList(sheetContext),
                                          cancelButton: CupertinoActionSheetAction(
                                                  child: Text(S.of(sheetContext).cancel),
                                                  onPressed: () =>
                                                      Navigator.of(sheetContext).pop())));
                                                      },
                            ),

                            Selector<SettingsProvider, bool>(
                              selector: (_, model) =>
                                  model.useAccessibilityColoring,
                              builder: (_, bool value, __) =>
                                  PlatformSettingSwitch(
                                title: Text(S.of(context).accessibility_coloring),
                                subtitle: Text(
                                    S.of(context).high_contrast_color_description),
                                secondary:
                                    const Icon(Icons.accessibility_new_rounded),
                                value: value,
                                onChanged: (bool value) {
                                  HapticFeedbackUtil.selection();
                                  SettingsProvider.getInstance()
                                      .useAccessibilityColoring = value;
                                  forumPageKey.currentState?.setState(() {});
                                },
                              ),
                            ),

                            Builder(
                              builder: (context) {
                              // Watch the followSystemPalette setting
                              bool isFollowingSystemPalette = PlatformX.isAndroid && context.read<SettingsProvider>().followSystemPalette;

                              // Conditionally build the ListTile for theme color
                              if (PlatformX.isMaterial(context)) {
                                return _SettingsRow(
                                  title: Text(S.of(context).theme_color),
                                  subtitle: Text(
                                      S.of(context).theme_color_description),
                                  leading: const Icon(Icons.color_lens),
                                  trailing: PlatformX.isHarmonyOS ? DecoratedBox(decoration: BoxDecoration(
                                    shape: BoxShape.circle, color: Theme.of(context).colorScheme.primary), child: const SizedBox.square(dimension: 18)) : null,
                                  // Disable if following system palette
                                  enabled: !isFollowingSystemPalette,
                                  onTap: isFollowingSystemPalette
                                      ? null // Set onTap to null when disabled
                                      : () async {
                                          HapticFeedbackUtil.light();
                                          int initialColor = context.read<SettingsProvider>().primarySwatch;

                                          Widget picker(BuildContext c) => SwatchPickerDialog(initialSelectedColor: initialColor);
                                          final result = PlatformX.isHarmonyOS
                                              ? await showHarmonySheet<MaterialColor>(context, picker)
                                              : await showPlatformDialog<MaterialColor>(context: context, builder: picker);
                                          if (result != null && context.mounted) {
                                            context
                                                .read<SettingsProvider>()
                                                .setPrimarySwatch(result.toARGB32());
                                          }
                                        },
                                );
                              } else {
                                return const SizedBox.shrink();
                              }
                            }
                        ),

                            if (supportsDynamicColor)
                              Selector<SettingsProvider, bool>(
                                selector: (_, settings) => settings.followSystemPalette,
                                builder: (context, followSystemPaletteValue, _) {
                                  return PlatformSettingSwitch(
                                    title: Text(S.of(context).follow_system_palette),
                                    subtitle: Text(S.of(context).follow_system_palette_description),
                                    secondary: const Icon(Icons.palette_outlined),
                                    value: followSystemPaletteValue,
                                    onChanged: (bool value) {
                                      HapticFeedbackUtil.selection();
                                      context.read<SettingsProvider>().followSystemPalette = value;
                                    },
                                  );
                                },
                              ),

                            _SettingsRow(
                              choices: _buildThemeList, inlineValue: true, title: Text(S.of(context).theme),
                              subtitle: Text(context
                                      .select<SettingsProvider, ThemeType>(
                                          (s) => s.themeType)
                                      .displayTitle(context) ??
                                  "null"),
                              leading: const Icon(Icons.brightness_4),
                              onTap: () {
                                HapticFeedbackUtil.light();
                                showPlatformModalSheet(
                                  context: context,
                                  builder: (BuildContext sheetContext) =>
                                      PlatformContextMenu(
                                          actions: _buildThemeList(sheetContext),
                                          cancelButton: CupertinoActionSheetAction(
                                                  child: Text(S.of(sheetContext).cancel),
                                                  onPressed: () =>
                                                  Navigator.of(sheetContext).pop())));
                                                  },
                            ),
                            if (!harmony) proxyRow,
                            if (context.select<SettingsProvider, bool>(
                                (value) => value.hiddenNotifications.isNotEmpty))
                              _SettingsRow(
                                title:
                                Text(S.of(context).show_hidden_notifications),
                                subtitle: Text(S
                                    .of(context)
                                    .show_hidden_notifications_description),
                                leading: const Icon(Icons.notifications_off),
                                onTap: () {
                                      HapticFeedbackUtil.light();
                                      context
                                        .read<SettingsProvider>()
                                        .hiddenNotifications = [];
                                      }
                              ),
                            PlatformSettingSwitch(
                              title: Text(S.of(context).haptic_feedback),
                              subtitle: Text(S.of(context).haptic_feedback_description),
                              secondary: PlatformX.isMaterial(context)
                                  ? const Icon(Icons.vibration)
                                  : const Icon(CupertinoIcons.hand_raised),
                              value: context.select<SettingsProvider, bool>(
                                  (s) => s.hapticFeedbackEnabled),
                              onChanged: (bool value) {
                                context.read<SettingsProvider>().hapticFeedbackEnabled = value;
                                if (value) {
                                  HapticFeedback.selectionClick();
                                }
                              },
                            ),
                      ]),
                      _group(strings.harmony_network, [
                            if (harmony) proxyRow,
                            ValueListenableBuilder<PersonInfo?>(
                              valueListenable: StateProvider.personInfo,
                              builder: (context, personInfo, __) {
                                final isVisitor = (personInfo == null);
                                return PlatformSettingSwitch(
                                  title: Text(S.of(context).use_webvpn_title),
                                  secondary: const Icon(Icons.network_cell),
                                  subtitle: Text(S.of(context).use_webvpn_description),
                                  value: isVisitor
                                      ? false
                                      : context.select<SettingsProvider, bool>(
                                          (s) => s.useWebvpn),
                                  onChanged: isVisitor
                                      ? null
                                      : (bool value) async {
                                          HapticFeedbackUtil.selection();
                                          context.read<SettingsProvider>().useWebvpn = value;
                                        },
                                );
                              },
                            )
                      ]),
                      if (PlatformX.isWindows)
                        Card(
                          child: PlatformSettingSwitch(
                              title: Text(S.of(context).windows_auto_start_title),
                              secondary: const Icon(Icons.settings_power),
                              subtitle: Text(
                                  S.of(context).windows_auto_start_description),
                              value: WindowsAutoStart.autoStart,
                              onChanged: (bool value) async {
                                WindowsAutoStart.autoStart = value;
                                await Noticing.showNotice(
                                    context,
                                    S
                                        .of(context)
                                        .windows_auto_start_wait_dialog_message,
                                    title: S
                                        .of(context)
                                        .windows_auto_start_wait_dialog_title,
                                    useSnackBar: false);
                                setState(() {});
                              }),
                        ),

                      // FDUHOLE
                      if (PlatformX.isHarmonyOS)
                        HarmonyGroup(indent: 16, children: [
                          _sectionLink(context, _SettingsSection.forum, strings.forum, Icons.forum_outlined,
                            detail: context.watch<ForumProvider>().userInfo?.user_id?.toString()),
                          _sectionLink(context, _SettingsSection.about, strings.about, Icons.info_outline_rounded),
                        ])
                      else _buildForumSettingsCard(context),
                      if (!PlatformX.isHarmonyOS && PlatformX.isDebugMode(context))
                        //Theme Selection
                        Card(
                          child: _SettingsRow(
                            title: Text(S.of(context).theme),
                            leading: PlatformX.isMaterial(context)
                                ? const Icon(Icons.color_lens)
                                : const Icon(CupertinoIcons.color_filter),
                            subtitle: Text(PlatformX.isMaterial(context)
                                ? S.of(context).material
                                : S.of(context).cupertino),
                            onTap: () => PlatformX.isMaterial(context)
                                ? PlatformProvider.of(context)!
                                    .changeToCupertinoPlatform()
                                : PlatformProvider.of(context)!
                                    .changeToMaterialPlatform(),
                          ),
                        ),
                      if (PlatformX.isHarmonyOS ? SettingsProvider.getInstance().debugMode : PlatformX.isDebugMode(context))
                        Card(
                            child: _SettingsRow(
                                title: const Text("Fancy Watermark"),
                                leading: const Icon(Icons.numbers),
                                subtitle: const Text(
                                    "[WARNING: DEBUG FEATURE] Visible watermark"),
                                onTap: () {
                                  if (SettingsProvider.getInstance()
                                      .visibleWatermarkMode) {
                                    SettingsProvider.getInstance()
                                        .lightWatermarkColor = 0x2a000000;
                                    SettingsProvider.getInstance()
                                        .darkWatermarkColor = 0x2a000000;
                                    SettingsProvider.getInstance()
                                        .visibleWatermarkMode = false;
                                  } else {
                                    SettingsProvider.getInstance()
                                        .lightWatermarkColor = 0x04000000;
                                    SettingsProvider.getInstance()
                                        .darkWatermarkColor = 0x0a000000;
                                    SettingsProvider.getInstance()
                                        .visibleWatermarkMode = true;
                                  }
                                  FlutterApp.restartApp(context);
                                })),

                  // About
                  if (!PlatformX.isHarmonyOS) _buildAboutCard(context)
    ]);
    if (PlatformX.isHarmonyOS) return Column(children: [
      HarmonySheetHeader(title: strings.settings, close: () => closeHarmonySheet(context)),
      Expanded(child: list),
    ]);
    return PlatformScaffold(appBar: PlatformAppBarX(title: Text(strings.settings)),
      body: SafeArea(child: WithScrollbar(controller: PrimaryScrollController.of(context),
        child: DanxiRefresh(edgeOffset: MediaQuery.paddingOf(context).top,
          color: Theme.of(context).colorScheme.secondary, backgroundColor: DialogTheme.of(context).backgroundColor,
          onRefresh: () async { HapticFeedback.mediumImpact(); setState(() {}); }, child: list))));

  }

  Widget _buildForumSettingsCard(BuildContext context) {
    final rows = <Widget>[
              if (context.watch<ForumProvider>().isUserInitialized) ...[
                FutureWidget<OTUser?>(
                  future: ForumRepository.getInstance().getUserProfile(),
                  successBuilder:
                      (BuildContext context, AsyncSnapshot<OTUser?> snapshot) =>
                          _SettingsRow(
                    choices: _buildFoldBehaviorList, inlineValue: true, title: Text(S.of(context).forum_nsfw_behavior),
                    leading: PlatformX.isMaterial(context)
                        ? const Icon(Icons.hide_image)
                        : const Icon(CupertinoIcons.eye_slash),
                    subtitle: Text(foldBehaviorFromInternalString(
                            snapshot.data!.config!.show_folded!)
                        .displayTitle(context)!),
                    onTap: () {
                      HapticFeedbackUtil.light();
                      showPlatformModalSheet(
                          context: context,
                          builder: (BuildContext sheetContext) =>
                              PlatformContextMenu(
                                actions: _buildFoldBehaviorList(sheetContext),
                                cancelButton: CupertinoActionSheetAction(
                                  child: Text(S.of(sheetContext).cancel),
                                  onPressed: () => Navigator.of(sheetContext).pop(),
                                ),
                              ));
                    },
                  ),
                  errorBuilder: (context, error, stackTrace) => _SettingsRow(
                    title: Text(S.of(context).forum_nsfw_behavior),
                    leading: PlatformX.isMaterial(context)
                        ? const Icon(Icons.hide_image)
                        : const Icon(CupertinoIcons.eye_slash),
                    subtitle: Text(S.of(context).fatal_error),
                    onTap: () {
                      HapticFeedbackUtil.light();
                      setState(() {});
                    }
                  ),
                  loadingBuilder: (context) => _SettingsRow(
                    title: Text(S.of(context).forum_nsfw_behavior),
                    leading: PlatformX.isMaterial(context)
                        ? const Icon(Icons.hide_image)
                        : const Icon(CupertinoIcons.eye_slash),
                    subtitle: Text(S.of(context).loading),
                    onTap: () {
                      HapticFeedbackUtil.light();
                      setState(() {});
                    }
                  ),
                ),
                OTNotificationSettingsTile(onSettingsUpdate: () => setState(() {})),
                Selector<SettingsProvider, bool>(
                    builder: (_, bool value, __) => PlatformSettingSwitch(
                          title: Text(S.of(context).forum_show_banner),
                          secondary: const Icon(Icons.campaign),
                          subtitle:
                              Text(S.of(context).forum_show_banner_description),
                          value: value,
                          onChanged: (bool value) {
                            HapticFeedbackUtil.light();
                            SettingsProvider.getInstance().isBannerEnabled =
                                  value;
                                  },
                        ),
                    selector: (_, model) => model.isBannerEnabled),
                Selector<SettingsProvider, bool>(
                    builder: (_, bool value, __) => PlatformSettingSwitch(
                          title: Text(S.of(context).ai_summary_enable),
                          secondary: const Icon(Icons.auto_awesome),
                          subtitle:
                              Text(S.of(context).ai_summary_enable_description),
                          value: value,
                          onChanged: (bool value) {
                            HapticFeedbackUtil.light();
                            SettingsProvider.getInstance().isAiSummaryEnabled =
                                value;
                          },
                        ),
                    selector: (_, model) => model.isAiSummaryEnabled),
                Selector<SettingsProvider, bool>(
                    builder: (_, bool value, __) => PlatformSettingSwitch(
                          title: Text(S.of(context).forum_clean_mode),
                          secondary: const Icon(Icons.ac_unit),
                          subtitle:
                              Text(S.of(context).forum_clean_mode_description),
                          value: value,
                          onChanged: (bool value) {
                            HapticFeedbackUtil.light();
                            if (value) {
                              _showCleanModeGuideDialog();
                            }
                            SettingsProvider.getInstance().cleanMode = value;
                          },
                        ),
                    selector: (_, model) => model.cleanMode),
                if (SettingsProvider.getInstance().tagSuggestionAvailable) ...[
                  Selector<SettingsProvider, bool>(
                      builder: (_, bool value, __) => PlatformSettingSwitch(
                          title: Text(S.of(context).recommended_tags),
                          secondary: const Icon(Icons.recommend),
                          subtitle:
                              Text(S.of(context).recommended_tags_availibity),
                          value: value,
                          onChanged: (bool value) async {
                            if (!value ||
                                await Noticing.showConfirmationDialog(
                                        context,
                                        S
                                            .of(context)
                                            .recommended_tags_description,
                                        title:
                                            S.of(context).recommended_tags) ==
                                    true) {
                              SettingsProvider.getInstance()
                                  .isTagSuggestionEnabled = value;
                            }
                          }),
                      selector: (_, model) => model.isTagSuggestionEnabled),
                ] else
                  _SettingsRow(
                    title: Text(S.of(context).recommended_tags),
                    leading: const Icon(Icons.recommend),
                    subtitle: Text(S.of(context).unavailable),
                    onTap: () {
                      HapticFeedbackUtil.light();
                      Noticing.showModalNotice(context,
                        title: S.of(context).recommended_tags,
                        message: S.of(context).recommended_tags_description);
                        },
                  ),
                _SettingsRow(
                  leading: Icon(PlatformIcons(context).tag),
                  title: Text(S.of(context).forum_hidden_tags),
                  subtitle: Text(S.of(context).forum_hidden_tags_description),
                  onTap: () async {
                    HapticFeedbackUtil.light();
                    await smartNavigatorPush(context, '/bbs/tags/blocklist');
                    forumPageKey.currentState?.setState(() {});
                  },
                ),
                _SettingsRow(
                  leading: Icon(PlatformIcons(context).photoLibrary),
                  title: Text(S.of(context).background_image),
                  subtitle: Text(S.of(context).background_image_description),
                  onTap: () async {
                    HapticFeedbackUtil.light();
                    if (SettingsProvider.getInstance().backgroundImagePath ==
                        null) {
                      final ImagePickerProxy picker =
                          ImagePickerProxy.createPicker();
                      final String? image = await picker.pickImage();
                      if (image == null || !mounted) return;
                      final String path =
                          (await getApplicationDocumentsDirectory()).path;
                      final File file = File(image);
                      final imagePath = '$path/background';
                      await file.copy(imagePath);
                      if (!mounted) return;
                      SettingsProvider.getInstance().backgroundImagePath =
                          imagePath;
                      forumPageKey.currentState?.setState(() {});
                    } else {
                      if (await Noticing.showConfirmationDialog(context,
                              S.of(context).background_image_already_set,
                              title: S.of(context).already_set) ==
                          true) {
                        final file = File(SettingsProvider.getInstance()
                            .backgroundImagePath!);
                        if (await file.exists()) {
                          await file.delete();
                          await FileImage(file).evict();
                        }
                        if (!mounted) return;
                        SettingsProvider.getInstance().backgroundImagePath =
                            null;
                        forumPageKey.currentState?.setState(() {});
                      }
                    }
                  },
                ),
                // Clear Cache
                _SettingsRow(
                  leading: Icon(PlatformIcons(context).settings),
                  title: Text(S.of(context).clear_cache),
                  subtitle: Text(_clearCacheSubtitle ??
                      S.of(context).clear_cache_description),
                  onTap: () async {
                    HapticFeedbackUtil.light();
                    await DefaultCacheManagerWithWebvpn().emptyCache();
                    setState(() {
                      _clearCacheSubtitle = S.of(context).cache_cleared;
                    });
                  },
                ),
                if (PlatformX.isHarmonyOS ? SettingsProvider.getInstance().debugMode : PlatformX.isDebugMode(context))
                  _SettingsRow(
                      leading: const Icon(Icons.speed),
                      title: const Text("Light Rendering"),
                      subtitle: const Text(
                          "[WARNING: DEBUG FEATURE] Disable Markdown Rendering"),
                      onTap: () {
                        HapticFeedbackUtil.light();
                        SettingsProvider.getInstance()
                                .isMarkdownRenderingEnabled =
                            !SettingsProvider.getInstance()
                                .isMarkdownRenderingEnabled;
                      }),
                _SettingsRow(
                  leading: null,
                  title: Text(S.of(context).modify_password),
                  onTap: () {
                    HapticFeedbackUtil.light();
                    BrowserUtil.openUrl(
                      Constant.FORUM_FORGOT_PASSWORD_URL, context);
                      }
                ),
                _SettingsRow(
                  leading: null,
                  title: Text(S.of(context).list_my_posts),
                  onTap: () {
                    HapticFeedbackUtil.light();
                    smartNavigatorPush(context, '/bbs/discussions',
                      arguments: {'showFilterByMe': true},
                      forcePushOnMainNavigator: true);
                      }
                ),
                _SettingsRow(
                  leading: null,
                  title: Text(S.of(context).list_my_replies),
                  onTap: () {
                    HapticFeedbackUtil.light();
                    smartNavigatorPush(context, '/bbs/postDetail',
                      arguments: {'myReplies': true},
                      forcePushOnMainNavigator: true);
                      }
                ),
                _SettingsRow(
                  leading: null,
                  title: Text(S.of(context).list_view_history),
                  onTap: () {
                    HapticFeedbackUtil.light();
                    smartNavigatorPush(context, '/bbs/postDetail',
                      arguments: {'viewHistory': true},
                      forcePushOnMainNavigator: true);
                      }
                ),
                _SettingsRow(
                  leading: null,
                  title: Text(S.of(context).list_my_punishments),
                  onTap: () {
                    HapticFeedbackUtil.light();
                    smartNavigatorPush(context, "/bbs/postDetail",
                      arguments: {"punishmentHistory": true});
                      }
                ),
              ],
              _SettingsRow(
                leading: null,
                title: context.read<ForumProvider>().isUserInitialized
                    ? Text(
                        S.of(context).logout,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error),
                      )
                    : Text(
                        S.of(context).login,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.secondary),
                      ),
                onTap: () async {
                  if (!context.read<ForumProvider>().isUserInitialized) {
                    HapticFeedbackUtil.light();
                    if (SettingsProvider.getInstance().forumToken == null) {
                      Noticing.showNotice(
                          context, S.of(context).login_from_forum_page,
                          title: S.of(context).login);
                    } else {
                      await ForumRepository.getInstance().initializeRepo();
                      onLogout();
                      setState(() {});
                    }
                  } else {
                    HapticFeedbackUtil.medium();
                    if (await Noticing.showConfirmationDialog(
                          context, S.of(context).logout_forum,
                          title: S.of(context).logout,
                          isConfirmDestructive: true) ==
                      true) {
                        HapticFeedbackUtil.heavy();
                    if (!mounted) return;
                    ProgressFuture progressDialog = showDanxiProgressDialog(
                        loadingText: S.of(context).logout, context: context);
                    try {
                      await ForumRepository.getInstance().logout();
                      while (auxiliaryNavigatorState?.canPop() == true) {
                        auxiliaryNavigatorState?.pop();
                      }
                      forumPageKey.currentState?.listViewController
                          .notifyUpdate();
                    } finally {
                      progressDialog.dismiss(showAnim: false);
                    }
                    }
                  }
                },
              ),
    ];
    if (PlatformX.isHarmonyOS) return HarmonyGroup(indent: 16, children: rows);
    return Card(
      child: Column(
        children: [
          ExpansionTileX(
            leading: Icon(PlatformIcons(context).accountCircle),
            title: Text(S.of(context).forum),
            subtitle: Text(context.read<ForumProvider>().isUserInitialized
                ? S.of(context).forum_user_id(
                    context.read<ForumProvider>().userInfo!.user_id ?? "null")
                : S.of(context).not_logged_in),
            children: rows,
          ),
        ],
      ),
    );
  }

  static const String CLEAN_MODE_EXAMPLE = '`差不多得了😅，自己不会去看看吗😇`';

  Future _showCleanModeGuideDialog() => showPlatformDialog(
      context: context,
      builder: (dialogContext) => PlatformAlertDialog(
            title: Text(S.of(dialogContext).forum_clean_mode),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(S.of(dialogContext).forum_clean_mode_detail),
                const SizedBox(height: 8),
                Text(S.of(dialogContext).before_enabled),
                const SizedBox(height: 4),
                PostRenderWidget(
                  render: kMarkdownRender,
                  content: CLEAN_MODE_EXAMPLE,
                  hasBackgroundImage: false,
                ),
                const SizedBox(height: 8),
                Text(S.of(dialogContext).after_enabled),
                const SizedBox(height: 4),
                PostRenderWidget(
                  render: kMarkdownRender,
                  content: CleanModeFilter.cleanText(CLEAN_MODE_EXAMPLE),
                  hasBackgroundImage: false,
                ),
              ],
            ),
            actions: [
              TextButton(
                child: Text(S.of(dialogContext).i_see),
                onPressed: () => Navigator.of(dialogContext).pop(),
              )
            ],
          ));

  Future<void> _contactDevelopers(BuildContext context) async {
                        HapticFeedbackUtil.light();
                        bool? sendEmail = await Noticing.showConfirmationDialog(
                            context,
                            S
                                .of(context)
                                .our_email_is(S.of(context).feedback_email),
                            confirmText: S.of(context).send_email,
                            cancelText: S.of(context).i_see,
                            title: S.of(context).contact_us);
                        if (sendEmail == true && mounted) {
                          if (PlatformX.isHarmonyOS) {
                            final strings = S.of(context);
                            final emailUri = Uri(
                              scheme: 'mailto',
                              path: strings.feedback_email,
                              query: 'subject=${Uri.encodeComponent(strings.app_feedback)}',
                            );
                            bool opened = false;
                            try {
                              opened = await launchUrl(emailUri);
                            } on PlatformException {
                              // Keep the address available when a mail app cannot open.
                            }
                            if (!opened && context.mounted) {
                              await Clipboard.setData(
                                  ClipboardData(text: strings.feedback_email));
                              if (context.mounted) {
                                Noticing.showNotice(context, strings.feedback_email);
                              }
                            }
                            return;
                          }
                          final Email email = Email(
                            body: '',
                            subject: S.of(context).app_feedback,
                            recipients: [S.of(context).feedback_email],
                            isHTML: false,
                          );
                          if (!mounted) return;
                          await FlutterEmailSender.send(email);
                        }

  }

  Widget _buildAboutCard(BuildContext context) {
    final inAppReview = InAppReview.instance;
    if (PlatformX.isHarmonyOS) {
      final strings = S.of(context);
      final theme = Theme.of(context);
      Widget action(String title, IconData icon, VoidCallback open) => _SettingsRow(leading: Icon(icon), title: Text(title),
        trailing: const Icon(Icons.chevron_right_rounded, size: 18), onTap: open);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 14, 20, 18), child: Row(children: [
          ClipRRect(borderRadius: BorderRadius.circular(17), child: Image.asset('assets/graphics/danxi_icon.png', width: 64, height: 64)),
          const SizedBox(width: 14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(strings.harmony_app_title, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
            SelectableText('${strings.version} ${FlutterApp.harmonyReleaseLabel}', style: theme.textTheme.bodySmall),
          ])),
        ])),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text(strings.app_description)),
        HarmonySectionLabel(strings.terms_and_conditions_title),
        HarmonyGroup(indent: 16, children: [
          action(strings.app_user_agreement, Icons.article_outlined, () => BrowserUtil.openUrl(Constant.APP_USER_AGREEMENT_URL, context)),
          action(strings.app_privacy_policy, Icons.privacy_tip_outlined, () => BrowserUtil.openUrl(Constant.APP_PRIVACY_POLICY_URL, context)),
          action(strings.open_source_software_licenses, Icons.description_outlined, () => smartNavigatorPush(context, '/about/openLicense', arguments: {'items': _LICENSE_ITEMS})),
        ]),
        HarmonyGroup(indent: 16, children: [
          action(strings.project_page, Icons.code_rounded, () => BrowserUtil.openUrl(strings.project_url, context)),
          action(strings.contact_us, Icons.mail_outline_rounded, () => _contactDevelopers(context)),
          action(strings.diagnostic_information, Icons.monitor_heart_outlined, () => smartNavigatorPush(context, '/diagnose')),
          FutureBuilder<bool>(future: inAppReview.isAvailable(), builder: (_, snapshot) => snapshot.data == true
            ? action(strings.rate, Icons.star_outline_rounded, () => inAppReview.openStoreListing()) : const SizedBox.shrink()),
        ]),
        HarmonySectionLabel(strings.authors),
        HarmonyGroup(indent: 64, children: [for (final person in Constant.getDevelopers(context)) _SettingsRow(
          leading: CircleAvatar(radius: 17, backgroundImage: AssetImage(person.imageUrl)),
          title: Text(person.name), onTap: () => BrowserUtil.openUrl(person.url, context),
          trailing: const Icon(Icons.chevron_right_rounded, size: 18))]),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text(strings.author_descriptor, style: theme.textTheme.bodySmall)),
        HarmonySectionLabel(strings.acknowledgements),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8), child: PostRenderWidget(
          render: kMarkdownRenderFactory(null), content: strings.acknowledgements_markdown, hasBackgroundImage: false,
          onTapLink: (url) => BrowserUtil.openUrl(url!, context))),
      ]);
    }
    final Color originalDividerColor = Theme.of(context).dividerColor;
    final double avatarSize =
        (ViewportUtils.getMainNavigatorWidth(context) - 120) / 8;
    final TextStyle? defaultText = Theme.of(context).textTheme.bodyMedium;
    final TextStyle linkText = Theme.of(context)
        .textTheme
        .bodyMedium!
        .copyWith(color: Theme.of(context).colorScheme.secondary);

    final developersIcons = Constant.getDevelopers(context)
        .map((e) => _SettingsRow(
              minLeadingWidth: 0,
              contentPadding: EdgeInsets.zero,
              leading: Container(
                  width: avatarSize,
                  height: avatarSize,
                  decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      image: DecorationImage(
                          fit: BoxFit.fill, image: AssetImage(e.imageUrl)))),
              title: Text(e.name),
              //subtitle: Text(e.description),
              onTap: () {
                HapticFeedbackUtil.light();
                BrowserUtil.openUrl(e.url, context);
                }
            ))
        .toList();
    final rows = <Widget>[
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.fromLTRB(25, 5, 25, 0),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      //Description
                      Text(S.of(context).app_description_title,
                          textScaler: TextScaler.linear(1.1)),
                      Divider(
                        color: originalDividerColor,
                      ),
                      Text(S.of(context).app_description),
                      const SizedBox(height: 16),
                      //Terms and Conditions
                      Text(S.of(context).terms_and_conditions_title,
                          textScaler: TextScaler.linear(1.1)),
                      Divider(
                        color: originalDividerColor,
                      ),
                      Text.rich(TextSpan(children: [
                        TextSpan(
                          style: defaultText,
                          text: S.of(context).terms_and_conditions_content,
                        ),
                        TextSpan(
                            style: linkText,
                            text: S.of(context).privacy_policy,
                            recognizer: TapGestureRecognizer()
                              ..onTap = () => BrowserUtil.openUrl(
                                  S.of(context).privacy_policy_url, context)),
                        TextSpan(
                          style: defaultText,
                          text: S.of(context).terms_and_conditions_content_end,
                        ),
                        TextSpan(
                          style: defaultText,
                          text: S.of(context).view_ossl,
                        ),
                        TextSpan(
                            style: linkText,
                            text: S.of(context).open_source_software_licenses,
                            recognizer: TapGestureRecognizer()
                              ..onTap = () => smartNavigatorPush(
                                  context, "/about/openLicense",
                                  arguments: {"items": _LICENSE_ITEMS})),
                      ])),
                      const SizedBox(height: 16),
                      //Acknowledgement
                      Text(S.of(context).acknowledgements,
                          textScaler: TextScaler.linear(1.1)),
                      Divider(color: originalDividerColor),
                      PostRenderWidget(
                        render: kMarkdownRenderFactory(null),
                        content: S.of(context).acknowledgements_markdown,
                        hasBackgroundImage: false,
                        onTapLink: (url) {
                          HapticFeedbackUtil.light();
                          BrowserUtil.openUrl(url!, null);
                          }
                      ),

                      const SizedBox(height: 16),

                      // Authors
                      Text(S.of(context).authors,
                          textScaler: TextScaler.linear(1.1)),
                      Divider(color: originalDividerColor),
                      const SizedBox(height: 4),
                      LayoutGrid(
                        columnSizes: [1.fr, 1.fr],
                        rowSizes: List.filled(
                            (developersIcons.length + 1) ~/ 2, auto),
                        children: developersIcons,
                      ),
                      const SizedBox(height: 16),
                      //Version
                      Align(
                        alignment: Alignment.centerRight,
                        child: SelectableText(
                          '${S.of(context).version} ${FlutterApp.versionName} build ${Pubspec.version.build.single} #${const String.fromEnvironment("GIT_HASH", defaultValue: "?")}',
                          textScaler: const TextScaler.linear(0.7),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: <Widget>[
                          Text(
                            S.of(context).author_descriptor,
                            textScaler: TextScaler.linear(0.7),
                            textAlign: TextAlign.right,
                          )
                        ],
                      ),
                    ]),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.bottomRight,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  children: <Widget>[
                    FutureBuilder<bool>(
                      builder:
                          (BuildContext context, AsyncSnapshot<bool> snapshot) {
                        if (snapshot.hasError || snapshot.data == false) {
                          return const SizedBox.shrink();
                        }
                        return TextButton(
                          child: Text(S.of(context).rate),
                          onPressed: () {
                            HapticFeedbackUtil.light();
                            inAppReview.openStoreListing(
                              appStoreId: Constant.APPSTORE_APPID,
                            );
                          },
                        );
                      },
                      future: inAppReview.isAvailable(),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      child: Text(S.of(context).contact_us),
                      onPressed: () => _contactDevelopers(context),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      child: Text(S.of(context).project_page),
                      onPressed: () {
                        HapticFeedbackUtil.light();
                        BrowserUtil.openUrl(S.of(context).project_url, context);
                      },
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      child: Text(S.of(context).diagnostic_information),
                      onPressed: () {
                        HapticFeedbackUtil.light();
                        smartNavigatorPush(context, "/diagnose");
                      },
                    ),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
            ],
          ),
    ];
    return Card(
        child: ExpansionTileX(
            maintainState: true,
            leading: PlatformX.isMaterial(context)
                ? const Icon(Icons.info)
                : const Icon(CupertinoIcons.info_circle),
            title: Text(S.of(context).about),
            children: rows));
  }
}

/// Settings retain their descriptive text and expose concise values at the trailing edge.
class _SettingsRow extends ListTile {
  const _SettingsRow({super.leading, super.title, super.subtitle, super.trailing, super.onTap,
    super.enabled, super.contentPadding, super.minLeadingWidth, this.inlineValue = false, this.choices});
  final List<Widget> Function(BuildContext)? choices;
  final bool inlineValue;
  @override
  Widget build(BuildContext context) {
    if (!PlatformX.isHarmonyOS) return super.build(context);
    final theme = Theme.of(context);
    final value = subtitle;
    final detail = DefaultTextStyle(style: theme.textTheme.bodyMedium!.copyWith(color: theme.colorScheme.onSurfaceVariant),
      child: value ?? const SizedBox.shrink());
    late BuildContext anchor;
    Future<void> choose() async {
      HapticFeedbackUtil.light();
      final current = value is Text ? value.data : null;
      final rows = choices!(anchor).whereType<PlatformContextMenuItem>();
      final selected = await showHarmonyMenu<PlatformContextMenuItem>(anchor, [
        for (final row in rows) if (row.child case Text(data: final String label))
          HarmonyMenuItem(row, label, checked: label == current, enabled: row.onPressed != null),
      ]);
      if (context.mounted) selected?.onPressed?.call();
    }
    return ListTile(
      enabled: enabled, onTap: choices != null && enabled ? choose : onTap, minTileHeight: 48,
      leading: leading is CircleAvatar ? leading : null,
      title: title,
      subtitle: inlineValue ? null : value == null ? null : detail,
      trailing: (onTap == null && trailing == null && !inlineValue) ? null : Builder(builder: (c) { anchor = c; return Row(
        mainAxisSize: MainAxisSize.min, children: [
          if (trailing != null && trailing is! Icon) trailing!,
          if (inlineValue && value != null) ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .39),
            child: detail),
          if (onTap != null) Padding(padding: const EdgeInsetsDirectional.only(start: 4), child:
            HarmonyGlyph(inlineValue ? HarmonySymbols.down : HarmonySymbols.next,
              size: 14, color: theme.colorScheme.onSurfaceVariant)),
        ]); }),
    );
  }
}

class Developer {
  final String name;
  final String imageUrl;
  final String description;
  final String url;

  const Developer(this.name, this.imageUrl, this.url, this.description);
}

class OTNotificationSettingsWidget extends StatefulWidget {
  final VoidCallback onUpdate;
  const OTNotificationSettingsWidget({super.key, required this.onUpdate});

  @override
  State<OTNotificationSettingsWidget> createState() =>
      _OTNotificationSettingsWidgetState();
}

class _OTNotificationSettingsWidgetState
    extends State<OTNotificationSettingsWidget> {
  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: _buildNotificationSettingsList(context),
    );
  }

  List<Widget> _buildNotificationSettingsList(BuildContext context) {
    List<Widget> list = [];
    if (context.read<ForumProvider>().userInfo?.config?.notify == null) {
      return [Text(S.of(context).fatal_error)];
    }
    getNotifyListNonNull() =>
        context.read<ForumProvider>().userInfo!.config!.notify!;
    for (var value in OTNotificationTypes.values) {
      list.add(PlatformSettingSwitch(
          title: Text(value.displayTitle(context) ?? "null"),
          value: getNotifyListNonNull().contains(value.internalString()),
          onChanged: (newValue) {
            bool changed = false;
            if (newValue == true &&
                !getNotifyListNonNull().contains(value.internalString())) {
              getNotifyListNonNull().add(value.internalString());
              updateOTUserProfile(context);
              changed = true;
            } else if (newValue == false &&
                getNotifyListNonNull().contains(value.internalString())) {
              getNotifyListNonNull().remove(value.internalString());
              updateOTUserProfile(context);
              changed = true;
            }
            if (changed) {
              setState(() {});
              widget.onUpdate();
            }
          }));
    }
    return list;
  }
}

class OTNotificationSettingsTile extends StatelessWidget {
  final VoidCallback onSettingsUpdate;

  const OTNotificationSettingsTile({super.key, required this.onSettingsUpdate});

  String _generateNotificationSettingsSummary(
      BuildContext context, List<String>? data) {
    List<String> summary = [];
    data?.forEach((element) {
      final text = notificationTypeFromInternalString(element)
          ?.displayShortTitle(context);
      if (text == null) return;
      summary.add(text);
    });
    return summary.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final icon = PlatformX.isMaterial(context)
        ? const Icon(Icons.notifications)
        : const Icon(CupertinoIcons.bell);

    if (PlatformX.isApplePlatform || PlatformX.isAndroid) {
      final loadingBuilder = (context) => _SettingsRow(
          title: Text(S.of(context).notification_settings),
          leading: icon,
          subtitle: Text(S.of(context).loading),
          onTap: onSettingsUpdate);
      final errorBuilder = (context, error, stackTrace) => _SettingsRow(
          title: Text(S.of(context).notification_settings),
          leading: icon,
          subtitle: Text(S.of(context).fatal_error),
          onTap: onSettingsUpdate);
      return FutureWidget<bool>(
          future: Permission.notification.isGranted,
          successBuilder:
              (BuildContext context, AsyncSnapshot<bool> permissionSnapshot) {
            if (permissionSnapshot.data == true) {
              if (!context.read<ForumProvider>().isUserInitialized) {
                return _SettingsRow(
                  title: Text(S.of(context).notification_settings),
                  leading: icon,
                  subtitle: Text(S.of(context).not_logged_in),
                  onTap: onSettingsUpdate,
                );
              }
              return FutureWidget<OTUser?>(
                future: ForumRepository.getInstance().getUserProfile(),
                successBuilder:
                    (BuildContext context, AsyncSnapshot<OTUser?> snapshot) =>
                        _SettingsRow(
                  title: Text(S.of(context).notification_settings),
                  leading: icon,
                  subtitle: Text(_generateNotificationSettingsSummary(
                      context, snapshot.data?.config?.notify)),
                  onTap: () {
                    showPlatformModalSheet(
                      context: context,
                      builder: (BuildContext sheetContext) {
                        Widget body = Padding(
                            padding: const EdgeInsets.all(16.0),
                            child: OTNotificationSettingsWidget(
                              onUpdate: onSettingsUpdate));
                        return PlatformX.isCupertino(context)
                            ? SafeArea(child: Card(child: body))
                            : SafeArea(child: body);
                      },
                    );
                  },
                ),
                errorBuilder: errorBuilder,
                loadingBuilder: loadingBuilder,
              );
            } else {
              return _SettingsRow(
                  title: Text(S.of(context).notification_settings),
                  leading: icon,
                  subtitle: Text(S.of(context).unauthorized),
                  onTap: () {
                    Permission.notification.request().then((value) {
                      if (value.isGranted) {
                        onSettingsUpdate();
                      }
                    });
                  });
            }
          },
          errorBuilder: errorBuilder,
          loadingBuilder: loadingBuilder);
    } else {
      return _SettingsRow(
          title: Text(S.of(context).notification_settings),
          leading: icon,
          subtitle: Text(S.of(context).unsupported),
          enabled: false);
    }
  }
}
