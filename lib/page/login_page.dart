import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/platform/harmony/harmony_design.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/util/browser_util.dart';
import 'package:dan_xi/util/master_detail_view.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/widget/dialogs/login_dialog.dart';
import 'package:dio5_log/overlay_draggable_button.dart';
import 'package:flutter/material.dart';
import 'package:dan_xi/provider/state_provider.dart';
import 'package:dan_xi/platform/harmony/harmony_dialogs.dart';
import 'package:provider/provider.dart';

class LoginPage extends StatelessWidget {
  const LoginPage({super.key, this.useHarmonyDesign = false});

  final bool useHarmonyDesign;

  @override
  Widget build(BuildContext context) {
    final settings = SettingsProvider.getInstance();
    final showDiagnostics = useHarmonyDesign
        ? settings.debugMode
        : PlatformX.isDebugMode(settings.preferences);
    if (showDiagnostics) {
      showDebugBtn(context, btnSize: 50);
    }
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final bool forumLoggedIn =
        context.watch<SettingsProvider>().forumToken != null;

    return ValueListenableBuilder<dynamic>(
      valueListenable: StateProvider.personInfo,
      builder: (context, personInfo, child) {
        final bool uisLoggedIn = personInfo != null;
        final bool canEnter = uisLoggedIn || forumLoggedIn;

        final form = Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (useHarmonyDesign) const HarmonyLoginHeader(),
                  _loginCard(
                    context,
                    title: S.of(context).login_uis,
                    subtitle: S.of(context).identity_service,
                    icon: Icons.account_balance_outlined,
                    logged: uisLoggedIn,
                    buttons: [
                      _gradientBtn(
                        context,
                        label: S.of(context).login_undergraduate,
                        tint: colorScheme.primary,
                        enabled: !uisLoggedIn,
                        onTap: () => LoginDialog.showLoginDialog(
                          context,
                          SettingsProvider.getInstance().preferences!,
                          StateProvider.personInfo,
                          true,
                        ),
                      ),
                      _gradientBtn(
                        context,
                        label: S.of(context).login_postgraduate,
                        secondary: true,
                        tint: colorScheme.primary,
                        enabled: !uisLoggedIn,
                        onTap: () => LoginDialog.showLoginDialog(
                          context,
                          SettingsProvider.getInstance().preferences!,
                          StateProvider.personInfo,
                          true,
                          isGraduate: true,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  _loginCard(
                    context,
                    title: S.of(context).login_danta_account,
                    subtitle: S.of(context).login_danta_community,
                    icon: Icons.forum_outlined,
                    logged: forumLoggedIn,
                    buttons: [
                      _gradientBtn(
                        context,
                        label: S.of(context).login_by_email_password,
                        secondary: true,
                        tint: colorScheme.primary,
                        enabled: !forumLoggedIn,
                        onTap: () async {
                          await smartNavigatorPush(
                            context,
                            "/bbs/login",
                            arguments: {"info": StateProvider.personInfo.value},
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextButton.icon(
                onPressed: () => smartNavigatorPush(context, '/diagnose'),
                icon: const Icon(Icons.troubleshoot_outlined),
                label: Text(S.of(context).diagnostic_information),
              ),
            ),
            if (!useHarmonyDesign) Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Align(
                alignment: Alignment.center,
                child: Text.rich(
                  TextSpan(
                    text: S.of(context).login_agreement,
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.textTheme.bodySmall?.color,
                    ),
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: GestureDetector(
                          onTap: () {
                            BrowserUtil.openUrl(
                              Constant.TERMS_AND_CONDITIONS_URL,
                              context,
                            );
                          },
                          child: Text(
                            S.of(context).terms_and_privacy,
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.primary,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (!useHarmonyDesign) const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: FilledButton(
                onPressed: canEnter
                    ? () {
                        SettingsProvider.getInstance().isLoggedIn = true;
                        StateProvider.isLoggedIn.value = true;
                        showFAQ(context);
                      }
                    : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  backgroundColor: canEnter
                      ? colorScheme.primary
                      : colorScheme.surfaceContainerHighest,
                  foregroundColor: canEnter
                      ? colorScheme.onPrimary
                      : theme.disabledColor,
                  disabledBackgroundColor: colorScheme.surfaceContainerHighest,
                ),
                child: Text(
                  S.of(context).enter_app,
                  style: TextStyle(fontSize: 16),
                ),
              ),
            ),
          ],
        );
        return Scaffold(
          body: SafeArea(
            child: useHarmonyDesign
                ? Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: form,
                    ),
                  )
                : form,
          ),
        );
      },
    );
  }

  Widget _loginCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required List<Widget> buttons,
    required bool logged,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      elevation: useHarmonyDesign ? 0 : 6,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: useHarmonyDesign
            ? const EdgeInsets.fromLTRB(18, 18, 18, 18)
            : const EdgeInsets.fromLTRB(24, 28, 24, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (useHarmonyDesign) ...[
                  HarmonyIconBadge(child: Icon(icon)),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: useHarmonyDesign ? 18 : 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (logged) ...[
                  const SizedBox(width: 8),
                  Icon(
                    Icons.check_circle,
                    color: colorScheme.primary,
                    size: 22,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            Text(
              logged ? S.of(context).logged_in : subtitle,
              style: TextStyle(
                color: logged
                    ? colorScheme.primary
                    : theme.textTheme.bodySmall?.color,
                fontSize: 14,
              ),
            ),
            SizedBox(height: useHarmonyDesign ? 14 : 24),
            if (useHarmonyDesign && buttons.length == 2)
              LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth < 260 ||
                      MediaQuery.textScalerOf(context).scale(16) > 20) {
                    return Column(
                      children: _interleave(
                        buttons,
                        const SizedBox(height: 10),
                      ),
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: buttons.first),
                      const SizedBox(width: 10),
                      Expanded(child: buttons.last),
                    ],
                  );
                },
              )
            else
              ..._interleave(buttons, const SizedBox(height: 14)),
          ],
        ),
      ),
    );
  }

  Widget _gradientBtn(
    BuildContext context, {
    required String label,
    required VoidCallback? onTap,
    required bool enabled,
    required Color tint,
    bool secondary = false,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    if (useHarmonyDesign) {
      final style = FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        textStyle: theme.textTheme.labelLarge?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      );
      final child = Text(label, textAlign: TextAlign.center);
      return secondary
          ? FilledButton.tonal(
              onPressed: enabled ? onTap : null,
              style: style,
              child: child,
            )
          : FilledButton(
              onPressed: enabled ? onTap : null,
              style: style,
              child: child,
            );
    }

    return InkWell(
      borderRadius: BorderRadius.circular(40),
      onTap: onTap,
      child: Ink(
        height: 52,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(40),
          gradient: enabled
              ? LinearGradient(
                  colors: [tint, tint.withValues(alpha: 0.8)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                )
              : null,
          color: enabled ? null : colorScheme.surfaceContainerHighest,
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: enabled ? colorScheme.onPrimary : theme.disabledColor,
              fontWeight: FontWeight.w600,
              fontSize: 16,
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _interleave(List<Widget> children, Widget separator) {
    if (children.isEmpty) return [];
    final List<Widget> output = [];
    for (var i = 0; i < children.length; i++) {
      output.add(children[i]);
      if (i != children.length - 1) output.add(separator);
    }
    return output;
  }

  Future<bool?> showFAQ(BuildContext context) {
    return showPlatformDialog(
      context: context,
      builder: (BuildContext context) => PlatformAlertDialog(
        title: PlatformText(
          S.of(context).welcome_feature,
          textAlign: TextAlign.center,
        ),
        content: PlatformText(
          S.of(context).welcome_prompt,
          textAlign: TextAlign.center,
        ),
        actions: <Widget>[
          PlatformDialogAction(
            child: PlatformText(S.of(context).skip),
            onPressed: () => Navigator.pop(context),
          ),
          PlatformDialogAction(
            child: PlatformText(S.of(context).i_see),
            onPressed: () {
              BrowserUtil.openUrl(Constant.FAQ_URL, context);
            },
          ),
        ],
      ),
    );
  }
}
