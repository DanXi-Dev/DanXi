import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/platform/harmony/harmony_browser.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

void main() {
  testWidgets(
    'the verification window completes after the service redirects back',
    (tester) async {
      final original = WebViewPlatform.instance;
      final webView = _TestWebView();
      WebViewPlatform.instance = webView;
      if (original != null) {
        addTearDown(() => WebViewPlatform.instance = original);
      }

      final service = Uri.parse('https://fdjwgl.fudan.edu.cn/student/grades');
      final identity = Uri.parse('https://id.fudan.edu.cn/');
      Uri? handedOff;
      bool? result;
      bool completed = false;

      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: S.delegate.supportedLocales,
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await HarmonyBrowser.open(
                    context,
                    identity,
                    authenticationHost: service.host,
                    onPageFinished: (url) async {
                      handedOff = url;
                      return true;
                    },
                  );
                  completed = true;
                },
                child: const Text('Verify'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Verify'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final delegate = webView.delegate;

      expect(webView.controller.initialUrl, identity);
      expect(
        await delegate.request(
          NavigationRequest(
            url: 'https://outside.example.test/',
            isMainFrame: true,
          ),
        ),
        NavigationDecision.prevent,
      );
      expect(
        await delegate.request(
          NavigationRequest(url: service.toString(), isMainFrame: true),
        ),
        NavigationDecision.navigate,
      );

      delegate.finished(service.toString());
      await tester.pump();
      expect(handedOff, isNull);
      expect(completed, isFalse);

      delegate.started(service.toString());
      delegate.finished(service.toString());
      await tester.pumpAndSettle();
      expect(handedOff, service);
      expect(completed, isTrue);
      expect(result, isTrue);
      expect(find.byType(HarmonyBrowser), findsNothing);
    },
  );
}

class _TestWebView extends WebViewPlatform {
  late _TestController controller;
  late _TestDelegate delegate;

  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => controller = _TestController(params);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => delegate = _TestDelegate(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _TestWidget(params);
}

class _TestController extends PlatformWebViewController {
  _TestController(super.params) : super.implementation();

  late Uri initialUrl;

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {}

  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    initialUrl = params.uri;
  }
}

class _TestDelegate extends PlatformNavigationDelegate {
  _TestDelegate(super.params) : super.implementation();

  late NavigationRequestCallback request;
  late PageEventCallback started;
  late PageEventCallback finished;

  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback callback,
  ) async {
    request = callback;
  }

  @override
  Future<void> setOnPageStarted(PageEventCallback callback) async {
    started = callback;
  }

  @override
  Future<void> setOnPageFinished(PageEventCallback callback) async {
    finished = callback;
  }

  @override
  Future<void> setOnProgress(ProgressCallback onProgress) async {}

  @override
  Future<void> setOnUrlChange(UrlChangeCallback onUrlChange) async {}

  @override
  Future<void> setOnWebResourceError(
    WebResourceErrorCallback onWebResourceError,
  ) async {}
}

class _TestWidget extends PlatformWebViewWidget {
  _TestWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
