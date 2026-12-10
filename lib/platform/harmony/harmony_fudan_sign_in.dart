import 'dart:convert';

import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/model/person.dart';
import 'package:dan_xi/repository/fdu/neo_login_tool.dart';

String? harmonyFudanSignInScript(Uri page, PersonInfo? person) {
  final user = person?.id;
  final password = person?.password;
  if (user == null ||
      user.isEmpty ||
      password == null ||
      password.isEmpty ||
      page.scheme != 'https' ||
      page.port != 443 ||
      page.userInfo.isNotEmpty) {
    return null;
  }
  final uis =
      page.host == Constant.UIS_HOST && page.path == '/authserver/login';
  if (!uis && page.host != FudanAuthenticationAPIV2.idHost) return null;

  final userSelector = uis ? '#username, #mobileUsername' : '#login-username';
  final passwordSelector = uis
      ? '#password, #mobilePassword'
      : '#login-password';
  final pathCheck = uis ? " || location.pathname !== '/authserver/login'" : '';
  return '''
    (() => {
      if (location.origin !== ${jsonEncode(page.origin)}$pathCheck) return false;
      const visible = element => element.getClientRects().length > 0;
      const findVisible = selector =>
        Array.from(document.querySelectorAll(selector)).find(visible);
      const username = findVisible(${jsonEncode(userSelector)});
      const password = findVisible(${jsonEncode(passwordSelector)});
      if (!username || !password || password.type !== 'password') return false;
      if (password.value || (username.value && username.value !== ${jsonEncode(user)})) {
        return true;
      }
      username.value = ${jsonEncode(user)};
      password.value = ${jsonEncode(password)};
      for (const field of [username, password]) {
        field.dispatchEvent(new Event('input', {bubbles: true}));
        field.dispatchEvent(new Event('change', {bubbles: true}));
      }
      const challenge = findVisible(
        'input[id*="captcha" i], input[name*="captcha" i], input[name="verifyCode"]'
      );
      if (challenge) return true;
      const login = findVisible('.el-button.content_submit');
      if (login && !login.disabled) login.click();
      else if ($uis && username.form) username.form.requestSubmit();
      return true;
    })()
  ''';
}
