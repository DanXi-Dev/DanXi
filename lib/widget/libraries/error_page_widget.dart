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

import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/repository/fdu/edu_service_repository.dart';
import 'package:dan_xi/repository/fdu/uis_login_tool.dart';
import 'package:dan_xi/repository/forum/forum_repository.dart';
import 'package:dan_xi/util/io/dio_utils.dart';
import 'package:dan_xi/util/noticing.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';

/// An exception thrown when both primary and fallback operations fail.
class FallbackException implements Exception {
  final Object primaryError;
  final StackTrace primaryStackTrace;
  final Object fallbackError;
  final StackTrace fallbackStackTrace;

  FallbackException({
    required this.primaryError,
    required this.primaryStackTrace,
    required this.fallbackError,
    required this.fallbackStackTrace,
  });

  @override
  String toString() => 'FallbackException: Both operations failed.\n'
      'Primary error: $primaryError\n'
      'Fallback error: $fallbackError';
}

/// A simple error page, usually shown as full-screen.
class ErrorPageWidget extends StatelessWidget {
  final Widget? icon;
  final String buttonText;
  final String errorMessage;
  final dynamic error;
  final StackTrace? trace;
  final VoidCallback? onTap;
  final TextStyle? errorMessageTextStyle;

  const ErrorPageWidget(
      {super.key,
      this.icon,
      required this.buttonText,
      required this.errorMessage,
      this.onTap,
      this.error,
      this.trace,
      this.errorMessageTextStyle});

  /// Try to parse error information from [error].
  static String generateUserFriendlyDescription(S locale, dynamic error,
      {StackTrace? stackTrace}) {
    if (error == null) return locale.unknown_error;
    String? errorType;

    if (error is DioException) {
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.transformTimeout:
          errorType = locale.connection_timeout;
          break;
        case DioExceptionType.badResponse:
          errorType = locale.response_error +
              (error.response?.statusCode?.toString() ?? locale.unknown_error);
          try {
            String? message =
                DioUtils.guessErrorMessageFromResponse(error.response);
            if ((message?.length ?? 0) > 100) {
              message = "${message?.substring(0, 100)}...";
            }
            errorType += "\n$message";
          } catch (_) {}
          break;
        case DioExceptionType.cancel:
          errorType = locale.connection_cancelled;
          break;
        case DioExceptionType.connectionError:
        case DioExceptionType.badCertificate:
        case DioExceptionType.unknown:
          return generateUserFriendlyDescription(locale, error.error);
      }
    } else if (error is StateError) {
      switch (error.message) {
        case 'No element':
          errorType = locale.no_data_error;
          break;
      }
    } else if (error is NotLoginError) {
      errorType = error.errorMessage;
    } else if (error is FormatException) {
      errorType = locale.format_exception;
    } else if (error is ArgumentError) {
      if (error.message is String &&
          error.message.contains("must return a value of the future's type")) {
        errorType = locale.no_data_error;
      }
    } else if (error is CredentialsInvalidException) {
      errorType = locale.credentials_invalid;
    } else if (error is CaptchaNeededException) {
      errorType = locale.captcha_needed;
    } else if (error is NetworkMaintenanceException) {
      errorType = locale.under_maintenance;
    } else if (error is WeakPasswordException) {
      errorType = locale.weak_password;
    } else if (error is FallbackException) {
      final primaryDesc = generateUserFriendlyDescription(locale, error.primaryError);
      final fallbackDesc = generateUserFriendlyDescription(locale, error.fallbackError);
      errorType = '1. $primaryDesc\n2. $fallbackDesc';
    } else if (error is FudanApiException) {
      errorType = locale.fudan_api_exception;
    }
    return errorType ?? error.toString();
  }

  /// Build a new [ErrorPageWidget] with the given [error] and optional [stackTrace].
  ///
  /// If [buttonText] is not provided, it defaults to the localized "Retry" text. Or, if [buttonText] == "", the button will not be shown.
  factory ErrorPageWidget.buildWidget(BuildContext context, dynamic error,
      {StackTrace? stackTrace,
      String? buttonText,
      VoidCallback? onTap,
      TextStyle? errorMessageTextStyle}) {
    buttonText ??= S.of(context).retry;
    return ErrorPageWidget(
        buttonText: buttonText,
        errorMessage: generateUserFriendlyDescription(S.of(context), error,
            stackTrace: stackTrace),
        error: error,
        trace: stackTrace,
        onTap: onTap,
        errorMessageTextStyle: errorMessageTextStyle);
  }

  static String generateErrorDetails(dynamic error, StackTrace? trace) {
    if (error is FallbackException) {
      return 'Primary error: ${error.primaryError}\n'
          '${error.primaryStackTrace}\n\n'
          'Fallback error: ${error.fallbackError}\n'
          '${error.fallbackStackTrace}';
    }
    String errorInfo = error.toString();
    if (trace != null) {
      errorInfo += ("\n$trace");
    }
    return errorInfo;
  }

  @override
  Widget build(BuildContext context) {
    if (PlatformX.isHarmonyOS) {
      final theme = Theme.of(context);
      return Center(child: SingleChildScrollView(primary: false, padding: const EdgeInsets.all(16),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 360), child: Column(mainAxisSize: MainAxisSize.min, children: [
          icon ?? Icon(Icons.info_outline_rounded, color: theme.colorScheme.onSurfaceVariant, size: 30),
          const SizedBox(height: 12), Text(errorMessage, textAlign: TextAlign.center, style: errorMessageTextStyle ?? theme.textTheme.bodyMedium),
          if (buttonText.isNotEmpty || error != null) Padding(padding: const EdgeInsets.only(top: 12),
            child: Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
              if (error != null) TextButton(child: Text(S.of(context).error_detail), onPressed: () => Noticing.showModalNotice(
                context, title: S.of(context).error_detail, message: generateErrorDetails(error, trace), selectable: true)),
              if (buttonText.isNotEmpty) FilledButton.tonal(onPressed: onTap, child: Text(buttonText)),
            ])),
        ]))));
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[icon!, const SizedBox(height: 8)],
            Text(
              errorMessage,
              style: errorMessageTextStyle,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
            ),
            if (buttonText != "") ...[
              const SizedBox(height: 8),
              PlatformElevatedButton(
                onPressed: onTap,
                child: Text(buttonText),
              ),
            ],
            if (error != null) ...[
              const SizedBox(height: 8),
              PlatformTextButton(
                child: Text(S.of(context).error_detail),
                onPressed: () {
                  Noticing.showModalNotice(
                    context,
                    title: S.of(context).error_detail,
                    message: generateErrorDetails(error, trace),
                    selectable: true,
                  );
                },
              )
            ],
          ],
        ),
      ),
    );
  }
}
