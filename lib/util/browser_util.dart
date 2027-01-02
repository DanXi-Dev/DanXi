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
import 'dart:io' as io;
import 'dart:math';

import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/model/person.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/provider/state_provider.dart';
import 'package:dan_xi/repository/cookie/independent_cookie_jar.dart';
import 'package:dan_xi/repository/fdu/neo_login_tool.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/util/shared_preferences.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:url_launcher/url_launcher_string.dart';

class BrowserUtil {
  static WebViewEnvironment? _webViewEnvironment;

  /// Initialize the shared WebView2 environment used by embedded browsers.
  ///
  /// On Windows, WebView2 otherwise stores its user data next to the executable,
  /// which may be read-only depending on where DanXi was extracted or installed.
  static Future<void> initializeWebViewEnvironment() async {
    if (!PlatformX.isWindows || _webViewEnvironment != null) return;

    final supportDir = await getApplicationSupportDirectory();
    final userDataDir =
        io.Directory.fromUri(supportDir.uri.resolve('webview2/'));
    await userDataDir.create(recursive: true);

    _webViewEnvironment = await WebViewEnvironment.create(
      settings: WebViewEnvironmentSettings(
        userDataFolder: userDataDir.path,
      ),
    );
  }

  static InAppBrowserClassSettings getOptions(BuildContext context) =>
      InAppBrowserClassSettings(
          browserSettings: InAppBrowserSettings(
            toolbarTopBackgroundColor: Theme.of(context).cardTheme.color,
            hideTitleBar: true,
            hideToolbarBottom: true,
          ),
          webViewSettings: InAppWebViewSettings(
            sharedCookiesEnabled: true,
            javaScriptEnabled: true,
            useOnDownloadStart: true,
            incognito: true,
          ));

  /// Open a URL in the browser.
  ///
  /// Note: any external links in the app should be opened using this method.
  ///
  /// If we are on mobile platforms and we need overall control over the browser
  /// (i.e. [cookieJar] is not null or [needAutoLogin] is true),
  /// we will use [InAppBrowser] to open the URL; otherwise, the url is processed
  /// by the system, using something like an external browser app.
  static Future<void> openUrl(String url, BuildContext? context,
      [IndependentCookieJar? cookieJar, bool needAutoLogin = false]) async {
    // Sanitize URL
    url = Uri.encodeFull(Uri.decodeFull(url));

    if ((cookieJar == null && needAutoLogin == false) || PlatformX.isDesktop) {
      bool launched =
          await launchUrlString(url, mode: LaunchMode.externalApplication);
      if (!launched) {
        throw "This URL cannot be launched.";
      }
      return;
    }

    if (cookieJar != null) {
      WebUri uri = WebUri(url);
      CookieManager.instance().deleteCookies(url: uri);
      if (uri.host.startsWith(Constant.UIS_HOST)) {
        cookieJar.hostCookies.forEach((host, value) {
          value.forEach((path, value) {
            value.forEach((name, cookie) {
              CookieManager.instance().setCookie(
                  url: uri,
                  name: name,
                  path: cookie.cookie.path!,
                  value: cookie.cookie.value,
                  domain: cookie.cookie.domain);
            });
          });
        });
        cookieJar.domainCookies.forEach((host, value) {
          value.forEach((path, value) {
            value.forEach((name, cookie) {
              CookieManager.instance().setCookie(
                  url: uri,
                  name: name,
                  path: cookie.cookie.path!,
                  value: cookie.cookie.value,
                  domain: cookie.cookie.domain);
            });
          });
        });
      } else {
        var cookies = await cookieJar.loadForRequest(uri);
        for (var cookie in cookies) {
          CookieManager.instance().setCookie(
              url: uri,
              name: cookie.name,
              path: cookie.path!,
              value: cookie.value,
              domain: cookie.domain);
        }
      }
    }
    CustomInAppBrowser().openUrlRequest(
        urlRequest: URLRequest(url: WebUri(url)),
        settings: getOptions(context!));
  }

  /// Open an [InAppBrowser] for manual enhanced authentication (2FA).
  ///
  /// The browser navigates to [url] (typically the service URL that triggers
  /// a redirect to id.fudan.edu.cn). Credentials are auto-injected when the
  /// login page loads. Once the browser lands on [targetHost], cookies are
  /// extracted and imported into [FudanSession], and the returned [Future]
  /// completes.
  static Future<void> openForAuthentication(
      String url, String targetHost, BuildContext context) async {
    final completer = Completer<void>();

    final browser = AuthenticationInAppBrowser(
      targetHost: targetHost,
      completer: completer,
      webViewEnvironment: _webViewEnvironment,
    );
    try {
      await browser.openUrlRequest(
        urlRequest: URLRequest(url: WebUri(url)),
        settings: InAppBrowserClassSettings(
          browserSettings: InAppBrowserSettings(
            toolbarTopBackgroundColor: Theme.of(context).cardTheme.color,
            hideTitleBar: true,
            hideToolbarBottom: true,
          ),
          webViewSettings: InAppWebViewSettings(
            sharedCookiesEnabled: true,
            javaScriptEnabled: true,
            // Must NOT be incognito so that CookieManager can read cookies.
            incognito: false,
            // FIXME: Force desktop UA so id.fudan.edu.cn serves `/ac/` instead
            // of mobile `/ac-h5/`, which has two upstream bugs:
            // 1) "安全级别补充" (`supplement_type`) fails with "无可用认证方式";
            // 2) slider CAPTCHA resets the puzzle piece to x=0 on every drag.
            userAgent: Constant.DEFAULT_USER_AGENT_DESKTOP,
            preferredContentMode: UserPreferredContentMode.DESKTOP,
          ),
        ),
      );
    } catch (e, s) {
      FudanSession.fail2FA(e, s);
      rethrow;
    }

    return completer.future;
  }

  /// Builds JavaScript to auto-fill and submit the legacy UIS login page.
  static String _buildUisLoginJavaScript(PersonInfo info) =>
      '''try{
            document.getElementById('username').value = ${jsonEncode(info.id!)};
            document.getElementById('password').value = ${jsonEncode(info.password!)};
            document.forms[0].submit();
        }
        catch (e) {
            try{
                document.getElementById('mobileUsername').value = ${jsonEncode(info.id!)};
                document.getElementById('mobilePassword').value = ${jsonEncode(info.password!)};
                document.forms[0].submit();
            }
            catch (e) {
                console.log("Danta: Failed to auto login UIS", e);
            }
        }''';

  /// Builds JavaScript to auto-fill and submit both desktop (`/ac/`) and
  /// mobile (`/ac-h5/`) `id.fudan.edu.cn` login pages.
  static String _buildIdLoginJavaScript(PersonInfo info) => '''(() => {
        if (window.__dantaIdAutoLoginStarted) return;
        window.__dantaIdAutoLoginStarted = true;

        const username = ${jsonEncode(info.id!)};
        const password = ${jsonEncode(info.password!)};

        const isVisible = (el) => {
          if (!el) return false;
          const style = window.getComputedStyle(el);
          if (style.display === 'none' || style.visibility === 'hidden') return false;
          const rect = el.getBoundingClientRect();
          return rect.width > 0 && rect.height > 0;
        };

        const findElements = () => {
          let usernameInput = document.getElementById('login-username');
          let passwordInput = document.getElementById('login-password');

          // Mobile `/ac-h5/` omits `id`/`name` on inputs, while desktop `/ac/`
          // has a readonly `.el-input__inner` outside `form.login-form`.
          if (!isVisible(usernameInput) || !isVisible(passwordInput)) {
            const form = document.querySelector('form.login-form');
            if (form) {
              if (!isVisible(passwordInput)) {
                passwordInput = Array.from(
                  form.querySelectorAll('input[type="password"].el-input__inner')
                ).find(isVisible) || null;
              }
              if (!isVisible(usernameInput)) {
                usernameInput = Array.from(
                  form.querySelectorAll('.el-form-item:not(.code-input) input.el-input__inner')
                ).find((el) => el.type !== 'password' && !el.readOnly && isVisible(el)) || null;
              }
            }
          }

          const submitButton = document.querySelector('.el-button.content_submit');
          if (!isVisible(usernameInput) || !isVisible(passwordInput) || !isVisible(submitButton)) {
            return null;
          }
          return { usernameInput, passwordInput, submitButton };
        };

        const setInputValue = (input, value) => {
          input.value = value;
          input.dispatchEvent(new Event('input', { bubbles: true }));
          input.dispatchEvent(new Event('change', { bubbles: true }));
        };

        let attempts = 0;
        const maxAttempts = 50;

        const tryLogin = () => {
          try {
            const elements = findElements();
            if (!elements) {
              if (++attempts < maxAttempts) {
                setTimeout(tryLogin, 200);
              }
              return;
            }

            const { usernameInput, passwordInput, submitButton } = elements;
            setInputValue(usernameInput, username);
            setInputValue(passwordInput, password);

            // Let Vue finish updating button disabled state before clicking.
            setTimeout(() => {
              try {
                const codeInput = document.querySelector('form.login-form .code-input input.el-input__inner');
                if (isVisible(codeInput)) return;
                if (!submitButton.disabled) {
                  submitButton.click();
                }
              } catch (e) {
                console.log("Danta: Failed to submit auto login", e);
              }
            }, 0);
          } catch (e) {
            console.log("Danta: Failed to auto login", e);
          }
        };

        tryLogin();
      })();''';
}

class CustomInAppBrowser extends InAppBrowser {
  @override
  Future<GeolocationPermissionShowPromptResponse>
      androidOnGeolocationPermissionsShowPrompt(String origin) {
    if (origin == '''https://zlapp.fudan.edu.cn/''') {
      return Future.value(GeolocationPermissionShowPromptResponse(
          origin: origin, allow: true, retain: true));
    }
    // Only give geolocation permission on PAFD site
    return Future.value(GeolocationPermissionShowPromptResponse(
        origin: origin, allow: false, retain: false));
  }

  // Prompts the user with a In-App Review UI, when certain conditions are met.
  Future<void> requestStoreReviewWhenAppropriate() async {
    final InAppReview inAppReview = InAppReview.instance;
    if (await inAppReview.isAvailable()) {
      // Ensure requestReview is called only after the user used the app for a while
      // And ensure that the API is not called too frequently.
      // TODO: Any better ways to implement this?
      final XSharedPreferences preferences =
          await XSharedPreferences.getInstance();
      if (preferences.containsKey(SettingsProvider.KEY_FORUM_FOLDBEHAVIOR) ||
          preferences.containsKey(SettingsProvider.KEY_FORUM_SORTORDER)) {
        if (Random().nextDouble() > 0.997) inAppReview.requestReview();
      }
    }
  }

  @override
  void onDownloadStart(Uri url) {
    launchUrl(url, mode: LaunchMode.externalApplication);
  }

  @override
  Future<void> onLoadStop(WebUri? url) async {
    final info = StateProvider.personInfo.value;
    if (info == null || info.id == null || info.password == null) return;

    final urlStr = url?.toString() ?? '';
    if (urlStr.startsWith("https://uis.fudan.edu.cn/authserver/login")) {
      Future.delayed(const Duration(milliseconds: 1000)).then((_) =>
          webViewController?.evaluateJavascript(
              source: BrowserUtil._buildUisLoginJavaScript(info)));
    } else if (urlStr.startsWith("https://id.fudan.edu.cn/")) {
      webViewController?.evaluateJavascript(
          source: BrowserUtil._buildIdLoginJavaScript(info));
    }
  }

  @override
  void onExit() {
    // Request App Store/Google Play review after user closes the broswer.
    requestStoreReviewWhenAppropriate();
  }
}

/// An [InAppBrowser] that handles enhanced authentication (2FA) for Fudan
/// services. It auto-fills credentials on login pages and extracts cookies
/// once the user reaches the target service.
class AuthenticationInAppBrowser extends InAppBrowser {
  final String targetHost;
  final Completer<void> completer;
  final WebViewEnvironment? webViewEnvironment;

  AuthenticationInAppBrowser({
    required this.targetHost,
    required this.completer,
    required this.webViewEnvironment,
  }) : super(webViewEnvironment: webViewEnvironment);

  @override
  Future<void> onLoadStop(WebUri? url) async {
    final info = StateProvider.personInfo.value;
    if (info == null || info.id == null || info.password == null) return;

    final urlStr = url?.toString() ?? '';

    if (urlStr.startsWith('https://uis.fudan.edu.cn/authserver/login')) {
      Future.delayed(const Duration(milliseconds: 1000)).then((_) =>
          webViewController?.evaluateJavascript(
              source: BrowserUtil._buildUisLoginJavaScript(info)));
    } else if (urlStr.startsWith('https://id.fudan.edu.cn/')) {
      if (PlatformX.isMobile &&
          urlStr.startsWith('https://id.fudan.edu.cn/ac/')) {
        // FIXME: Paired with the desktop-UA workaround above. Desktop `/ac/`
        // uses `min-width: 900px` with `user-scalable=no`; override viewport so
        // the page fits and remains zoomable on phone screens.
        webViewController?.evaluateJavascript(
            source:
                "document.querySelector('meta[name=\"viewport\"]')?.setAttribute('content', 'width=960,user-scalable=yes');");
      }
      webViewController?.evaluateJavascript(
          source: BrowserUtil._buildIdLoginJavaScript(info));
    } else if (url?.host == targetHost) {
      // The user has completed 2FA and reached the target service.
      // Extract cookies and import them into FudanSession.
      await _extractAndImportCookies(url!);
      FudanSession.complete2FA();
      if (!completer.isCompleted) {
        completer.complete();
      }
      await close();
    }
  }

  @visibleForTesting
  static io.Cookie webViewCookieToIoCookie(Cookie c,
      {bool? webView2ReturnsSeconds}) {
    final rawExpiresDate = c.expiresDate;
    DateTime? expires;
    if (c.isSessionOnly != true &&
        rawExpiresDate != null &&
        rawExpiresDate > 0) {
      final shouldNormalizeWebView2 =
          webView2ReturnsSeconds ?? PlatformX.isWindows;
      // flutter_inappwebview_windows 0.7.0-beta.3 forwards the WebView2
      // DevTools timestamp in seconds even though Cookie.expiresDate is
      // documented as milliseconds. Keep this tolerant of a future fix.
      final expiresDate = shouldNormalizeWebView2 &&
              rawExpiresDate < DateTime.utc(2000).millisecondsSinceEpoch
          ? rawExpiresDate * Duration.millisecondsPerSecond
          : rawExpiresDate;
      expires = DateTime.fromMillisecondsSinceEpoch(expiresDate, isUtc: true);
    }

    return io.Cookie(c.name, '${c.value}')
      ..domain = c.domain
      ..path = c.path ?? '/'
      ..secure = c.isSecure ?? false
      ..httpOnly = c.isHttpOnly ?? false
      ..expires = expires;
  }

  Future<void> _extractAndImportCookies(WebUri url) async {
    final cookieManager = CookieManager.instance(
      webViewEnvironment: webViewEnvironment,
    );
    final controller = webViewController;
    if (controller == null) {
      throw StateError('Authentication WebView controller is unavailable');
    }

    // Import cookies from the target service host.
    final targetCookies = await cookieManager.getCookies(
      url: url,
      webViewController: controller,
    );
    final targetUri = Uri.parse(url.toString());
    await FudanSession.importCookies(
        targetCookies.map(webViewCookieToIoCookie).toList(), targetUri);

    // Also import cookies from id.fudan.edu.cn (including /idp/ scoped
    // cookies such as REQID/SSO session cookies) to maintain the session.
    for (final rawIdUrl in [
      'https://${FudanAuthenticationAPIV2.idHost}/',
      'https://${FudanAuthenticationAPIV2.idHost}/idp/',
    ]) {
      final idUrl = WebUri(rawIdUrl);
      final idCookies = await cookieManager.getCookies(
        url: idUrl,
        webViewController: controller,
      );
      final idUri = Uri.parse(rawIdUrl);
      await FudanSession.importCookies(
          idCookies.map(webViewCookieToIoCookie).toList(), idUri);
    }
  }

  @override
  void onExit() {
    if (!completer.isCompleted) {
      final error = Exception('User closed the authentication browser');
      FudanSession.fail2FA(error, StackTrace.current);
      completer.completeError(error);
    }
  }
}
