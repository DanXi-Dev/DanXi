import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/platform/harmony/harmony_browser.dart';
import 'package:dan_xi/platform/harmony/harmony_design.dart';
import 'package:dan_xi/platform/harmony/harmony_platform.dart';
import 'package:dan_xi/platform/harmony/harmony_sheet.dart';
import 'package:flutter/material.dart';

class HarmonyConsentPage extends StatefulWidget {
  const HarmonyConsentPage({super.key, required this.onAccepted});

  static const policyRevision = 1;
  final VoidCallback onAccepted;

  @override
  State<HarmonyConsentPage> createState() => _HarmonyConsentPageState();
}

class _HarmonyConsentPageState extends State<HarmonyConsentPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final accepted = await Navigator.of(context).push<bool>(
        HarmonySheetRoute<bool>(
          builder: (_) => const _ConsentSheet(),
          label: S.of(context).terms_and_privacy,
          fitContent: true,
          barrierDismissible: false,
        ),
      );
      if (accepted == true && mounted) widget.onAccepted();
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: const HarmonyLoginHeader(),
          ),
        ),
      ),
    ),
  );
}

class _ConsentSheet extends StatefulWidget {
  const _ConsentSheet();

  @override
  State<_ConsentSheet> createState() => _ConsentSheetState();
}

class _ConsentSheetState extends State<_ConsentSheet> {
  bool _saving = false;
  bool _saveFailed = false;

  Future<void> _agree() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      await HarmonyPlatform.savePrivacyConsentRevision(
        HarmonyConsentPage.policyRevision,
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveFailed = true;
        });
      }
      return;
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  void _openPolicy(String url) {
    if (!_saving) HarmonyBrowser.open(context, Uri.parse(url));
  }

  @override
  Widget build(BuildContext context) {
    final strings = S.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final buttonStyle = FilledButton.styleFrom(
      minimumSize: const Size(0, 46),
      shape: const StadiumBorder(),
      textStyle: theme.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
      ),
    );
    return PopScope<bool>(
      canPop: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 32, 22, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Image.asset(
                          'assets/graphics/danxi_icon.png',
                          width: 68,
                          height: 68,
                          excludeFromSemantics: true,
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Semantics(
                      header: true,
                      child: Text(
                        strings.harmony_app_title,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Icon(
                      Icons.admin_panel_settings_outlined,
                      size: 26,
                      color: colors.primary,
                    ),
                    const SizedBox(height: 22),
                    Text(
                      strings.harmony_consent_notice,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                    Wrap(
                      spacing: 16,
                      children: [
                        _policyLink(
                          strings.app_user_agreement,
                          Constant.APP_USER_AGREEMENT_URL,
                        ),
                        _policyLink(
                          strings.app_privacy_policy,
                          Constant.APP_PRIVACY_POLICY_URL,
                        ),
                      ],
                    ),
                    if (_saveFailed)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          strings.harmony_consent_save_failed,
                          style: TextStyle(color: colors.error),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonal(
                    onPressed: _saving
                        ? null
                        : HarmonyPlatform.closeApplication,
                    style: buttonStyle.copyWith(
                      backgroundColor: WidgetStatePropertyAll(
                        colors.surfaceContainer,
                      ),
                      foregroundColor: WidgetStatePropertyAll(colors.primary),
                    ),
                    child: Text(strings.harmony_consent_decline),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: _saving ? null : _agree,
                    style: buttonStyle,
                    child: Text(strings.harmony_consent_agree),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _policyLink(String title, String url) => TextButton(
    onPressed: _saving ? null : () => _openPolicy(url),
    style: TextButton.styleFrom(
      padding: EdgeInsets.zero,
      minimumSize: const Size(0, 40),
    ),
    child: Text(title),
  );
}
