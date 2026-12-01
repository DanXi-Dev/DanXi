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
import 'package:dan_xi/platform/harmony/harmony_browser.dart';
import 'package:dan_xi/platform/harmony/harmony_fudan_sign_in.dart';
import 'package:dan_xi/platform/harmony/harmony_platform.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/provider/state_provider.dart';
import 'package:dan_xi/repository/cookie/independent_cookie_jar.dart';
import 'package:dan_xi/repository/fdu/neo_login_tool.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/util/shared_preferences.dart';
import 'package:flutter/material.dart';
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

    if (PlatformX.isHarmonyOS) {
      final uri = Uri.parse(url);
      if (cookieJar != null) {
        for (final cookie in await cookieJar.loadForRequest(uri)) {
          await HarmonyPlatform.writeWebCookie(uri, cookie);
        }
      }
      if (context != null && context.mounted) {
        await HarmonyBrowser.open(
          context,
          uri,
          signInScript: (page) =>
              harmonyFudanSignInScript(page, StateProvider.personInfo.value),
        );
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
      String url, String targetHost, BuildContext context) {
    if (PlatformX.isHarmonyOS) {
      return _openHarmonyAuthentication(Uri.parse(url), targetHost, context);
    }
    final completer = Completer<void>();

    final browser = AuthenticationInAppBrowser(
      targetHost: targetHost,
      completer: completer,
      webViewEnvironment: _webViewEnvironment,
    );
    browser.openUrlRequest(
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
        ),
      ),
    );

    return completer.future;
  }

  static Future<void> _openHarmonyAuthentication(
    Uri start,
    String targetHost,
    BuildContext context,
  ) async {
    try {
      final completed = await HarmonyBrowser.open(
        context,
        start,
        authenticationHost: targetHost,
        signInScript: (page) => harmonyFudanSignInScript(
          page,
          FudanSession.enhancedAuthenticationUser ??
              StateProvider.personInfo.value,
        ),
        onPageFinished: (url) async {
          final cookies = await HarmonyPlatform.readWebCookies(url);
          if (cookies.isEmpty) return false;
          final idUri = Uri.https(FudanAuthenticationAPIV2.idHost, '/');
          final idCookies = await HarmonyPlatform.readWebCookies(idUri);
          await FudanSession.importCookies(cookies, url);
          await FudanSession.importCookies(idCookies, idUri);
          await FudanSession.forceSaveCookies();
          return true;
        },
      );
      if (completed != true) {
        throw StateError('Authentication window was closed');
      }
      FudanSession.complete2FA();
    } catch (error, stackTrace) {
      FudanSession.fail2FA(error, stackTrace);
      rethrow;
    }
  }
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

  String uisLoginJavaScript(PersonInfo info) =>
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

  String idLoginJavaScript(PersonInfo info) =>
      '''try{
            const usernameInput = document.getElementById('login-username');
            usernameInput.value = ${jsonEncode(info.id!)};
            usernameInput.dispatchEvent(new Event('input'));
            
            const passwordInput = document.getElementById('login-password');
            passwordInput.value = ${jsonEncode(info.password!)};
            passwordInput.dispatchEvent(new Event('input'));

            document.querySelector('.el-button.content_submit').click();
        }
        catch (e) {
            console.log("Danta: Failed to auto login UIS", e);
        }''';

  @override
  Future<dynamic> onLoadStop(url) async {
    if (url
            ?.toString()
            .startsWith("https://uis.fudan.edu.cn/authserver/login") ==
        true) {
      Future.delayed(const Duration(milliseconds: 1000)).then((_) =>
          webViewController?.evaluateJavascript(
              source: uisLoginJavaScript(StateProvider.personInfo.value!)));
    } else if (url?.toString().startsWith("https://id.fudan.edu.cn/") == true) {
      Future.delayed(const Duration(milliseconds: 1000)).then((_) =>
          webViewController?.evaluateJavascript(
              source: idLoginJavaScript(StateProvider.personInfo.value!)));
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

  String _uisLoginJavaScript(PersonInfo info) =>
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

  String _idLoginJavaScript(PersonInfo info) =>
      '''try{
            const usernameInput = document.getElementById('login-username');
            usernameInput.value = ${jsonEncode(info.id!)};
            usernameInput.dispatchEvent(new Event('input'));
            
            const passwordInput = document.getElementById('login-password');
            passwordInput.value = ${jsonEncode(info.password!)};
            passwordInput.dispatchEvent(new Event('input'));

            document.querySelector('.el-button.content_submit').click();
        }
        catch (e) {
            console.log("Danta: Failed to auto login", e);
        }''';

  @override
  Future<void> onLoadStop(WebUri? url) async {
    final info = StateProvider.personInfo.value;
    if (info == null) return;

    final urlStr = url?.toString() ?? '';

    if (urlStr.startsWith('https://uis.fudan.edu.cn/authserver/login')) {
      Future.delayed(const Duration(milliseconds: 1000)).then((_) =>
          webViewController?.evaluateJavascript(
              source: _uisLoginJavaScript(info)));
    } else if (urlStr.startsWith('https://id.fudan.edu.cn/')) {
      Future.delayed(const Duration(milliseconds: 1000)).then((_) =>
          webViewController?.evaluateJavascript(
              source: _idLoginJavaScript(info)));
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

    // Also import cookies from id.fudan.edu.cn to maintain the session.
    final idUrl = WebUri('https://${FudanAuthenticationAPIV2.idHost}/');
    final idCookies = await cookieManager.getCookies(
      url: idUrl,
      webViewController: controller,
    );
    final idUri = Uri.parse(idUrl.toString());
    await FudanSession.importCookies(
        idCookies.map(webViewCookieToIoCookie).toList(), idUri);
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
