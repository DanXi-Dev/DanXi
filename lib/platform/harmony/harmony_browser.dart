import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/platform/harmony/harmony_loading.dart';
import 'package:dan_xi/platform/harmony/harmony_chrome.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

class HarmonyBrowser extends StatefulWidget {
  const HarmonyBrowser({
    super.key,
    required this.url,
    this.authenticationHost,
    this.onPageFinished,
    this.signInScript,
  });

  final Uri url;
  final String? authenticationHost;
  final Future<bool> Function(Uri url)? onPageFinished;
  final String? Function(Uri url)? signInScript;

  static Future<bool?> open(
    BuildContext context,
    Uri url, {
    String? authenticationHost,
    Future<bool> Function(Uri url)? onPageFinished,
    String? Function(Uri url)? signInScript,
  }) => Navigator.of(context, rootNavigator: true).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => HarmonyBrowser(
        url: url,
        authenticationHost: authenticationHost,
        onPageFinished: onPageFinished,
        signInScript: signInScript,
      ),
    ),
  );

  @override
  State<HarmonyBrowser> createState() => _HarmonyBrowserState();
}

class _HarmonyBrowserState extends State<HarmonyBrowser> {
  late final PlatformWebViewController _controller;
  late final PlatformWebViewWidget _webView;
  late Uri _visibleUrl = widget.url;
  int _progress = 0;
  bool _failed = false;
  bool _checking = false;
  final Set<String> _signInAttemptedHosts = {};

  @override
  void initState() {
    super.initState();
    _controller = PlatformWebViewController(
      const PlatformWebViewControllerCreationParams(),
    );
    _webView = PlatformWebViewWidget(
      PlatformWebViewWidgetCreationParams(controller: _controller),
    );
    _configure();
  }

  Future<void> _configure() async {
    try {
      await _controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      final navigation = PlatformNavigationDelegate(
        const PlatformNavigationDelegateCreationParams(),
      );
      await navigation.setOnNavigationRequest(_onNavigationRequest);
      await navigation.setOnPageStarted((url) {
        if (!mounted) return;
        setState(() {
          _failed = false;
          _progress = 0;
          _visibleUrl = Uri.tryParse(url) ?? _visibleUrl;
        });
      });
      await navigation.setOnUrlChange((change) {
        final url = change.url;
        if (!mounted || url == null) return;
        setState(() => _visibleUrl = Uri.tryParse(url) ?? _visibleUrl);
      });
      await navigation.setOnProgress((progress) {
        if (mounted) setState(() => _progress = progress);
      });
      await navigation.setOnWebResourceError((error) {
        if (error.isForMainFrame == true && mounted) {
          setState(() => _failed = true);
        }
      });
      await navigation.setOnPageFinished(_onPageFinished);
      await _controller.setPlatformNavigationDelegate(navigation);
      await _controller.loadRequest(LoadRequestParams(uri: widget.url));
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  NavigationDecision _onNavigationRequest(NavigationRequest request) {
    final url = Uri.tryParse(request.url);
    if (url == null || (url.scheme != 'https' && url.scheme != 'http')) {
      return NavigationDecision.prevent;
    }
    final targetHost = widget.authenticationHost;
    if (targetHost != null && request.isMainFrame) {
      final isFudan =
          url.host == 'fudan.edu.cn' || url.host.endsWith('.fudan.edu.cn');
      if (url.scheme != 'https' ||
          url.port != 443 ||
          url.userInfo.isNotEmpty ||
          (!isFudan && url.host != targetHost)) {
        return NavigationDecision.prevent;
      }
    }
    return NavigationDecision.navigate;
  }

  Future<void> _onPageFinished(String value) async {
    final url = Uri.tryParse(value);
    if (!mounted || url == null || _failed) return;
    await _trySignIn(url);
    final handler = widget.onPageFinished;
    if (!mounted || handler == null || _checking) return;
    if (url.scheme != 'https' ||
        url.host != widget.authenticationHost ||
        url.host != _visibleUrl.host) {
      return;
    }
    _checking = true;
    try {
      if (await handler(url) &&
          mounted &&
          ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(true);
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      _checking = false;
    }
  }

  Future<void> _trySignIn(Uri url) async {
    final script = widget.signInScript?.call(url);
    if (script == null || !_signInAttemptedHosts.add(url.host)) return;
    try {
      for (final delay in [Duration.zero, const Duration(milliseconds: 450)]) {
        if (delay > Duration.zero) await Future<void>.delayed(delay);
        if (!mounted ||
            _visibleUrl.host != url.host ||
            _visibleUrl.path != url.path) {
          break;
        }
        final filled = await _controller.runJavaScriptReturningResult(script);
        if (filled == true) return;
      }
    } catch (_) {
      // The school page remains available for manual sign-in.
    }
    _signInAttemptedHosts.remove(url.host);
  }

  Future<void> _reload() async {
    setState(() {
      _failed = false;
      _progress = 0;
      _signInAttemptedHosts.clear();
    });
    await _configure();
  }

  @override
  Widget build(BuildContext context) {
    final text = S.of(context);
    final theme = Theme.of(context);
    final title = widget.authenticationHost == null
        ? _visibleUrl.host
        : text.enhanced_auth_title;
    return Scaffold(
      appBar: HarmonyTitleBar(title: title, onBack: () => Navigator.maybePop(context), actions: [
        HarmonyAction(
          label: text.refresh,
          icon: 'refresh',
          onPressed: _failed || widget.authenticationHost != null
              ? _reload
              : _controller.reload,
        ),
      ]),
      body: SafeArea(
        top: false,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _webView.build(context),
            if (!_failed && _progress < 100)
              Align(
                alignment: Alignment.topCenter,
                child: _progress == 0 ? const DanxiLoading() : LinearProgressIndicator(value: _progress / 100),
              ),
            if (_failed)
              ColoredBox(
                color: theme.scaffoldBackgroundColor,
                child: Center(
                  child: FilledButton.icon(
                    onPressed: _reload,
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(text.retry),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
