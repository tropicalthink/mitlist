import 'dart:io';

import 'package:dio/dio.dart';

import '../l10n/app_localizations.dart';
import '../services/api_error_mapper.dart';
import '../services/guest_check.dart';

String friendlyErrorMessage(Object error, AppLocalizations l10n) {
  // The guest check fails before any request is sent, so there is no server
  // message to prefer over it.
  if (error is GuestCheckException) {
    return switch (error.failure) {
      GuestCheckFailure.notConfigured => l10n.guestCheckNotConfigured,
      GuestCheckFailure.blocked => l10n.guestCheckBlocked,
      GuestCheckFailure.failed => l10n.guestCheckFailed,
    };
  }

  // Services wrap transport errors in ApiException. The backend's specific
  // message ("invite expired", "already a member of this group", ...) says
  // more than the generic fallback, but it is English: other languages get
  // the known ones in their own words, and the status's wording otherwise.
  if (error is ApiException) {
    final server = error.serverMessage;
    if (server != null && server.isNotEmpty) {
      final known = signupRefusalMessage(server, l10n) ??
          _fieldRefusal(server, l10n) ??
          _knownRefusal(server, l10n);
      if (known != null) return known;
      if (l10n.localeName.startsWith('en')) return _sentenceCase(server);
    }
    final cause = error.cause;
    if (cause != null) {
      return friendlyErrorMessage(cause, l10n);
    }
    return l10n.errorGenericRetry;
  }

  if (error is DioException) {
    final response = error.response;
    final statusCode = response?.statusCode;

    final foreign = error.error;
    if (foreign is NotOurServer) {
      return foreign.kind == ForeignAnswerKind.gateway
          ? l10n.errorServerHiccup
          : l10n.errorWifiSignIn;
    }

    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout) {
      return l10n.commonCheckConnection;
    }

    if (error.type == DioExceptionType.connectionError ||
        error.type == DioExceptionType.badCertificate) {
      return l10n.commonCheckConnection;
    }

    // No answer at all: a raw socket failure, a connection dropped before
    // the response, a captive portal breaking TLS. Dio files these under
    // `unknown`, which used to read as "something went wrong".
    if (error.response == null && error.error is IOException) {
      return l10n.commonCheckConnection;
    }

    if (statusCode != null) {
      if (statusCode >= 500) {
        return l10n.errorServerHiccup;
      }
      if (statusCode == 409) {
        return l10n.errorConflict;
      }
      // The only 402: a household at its free member limit refused a join.
      if (statusCode == 402) {
        return l10n.errorHouseholdFull;
      }
      if (statusCode == 404) {
        return l10n.errorNotFound;
      }
      if (statusCode == 403) {
        return l10n.errorNoPermission;
      }
      if (statusCode == 401) {
        return l10n.errorSignInAgain;
      }
    }
  }

  if (error is SocketException) {
    return l10n.commonCheckConnection;
  }

  return l10n.errorGenericRetry;
}

/// The server's words for a refused new account (`SIGNUP_MODE`), in the
/// reader's language; null for any other message. The OAuth callback gets
/// them as its `error` parameter, sign-up and guest creation as a 403.
String? signupRefusalMessage(String serverMessage, AppLocalizations l10n) {
  final m = serverMessage.toLowerCase();
  if (m.contains('new accounts are closed')) return l10n.authSignupClosedBody;
  if (m.contains('need an invite code')) return l10n.authSignupInviteBody;
  return null;
}

/// The reader's words for a server refusal people meet often; null for any
/// other. English keeps the server's own text, which says the same.
/// The server's refusal of a new password or an email address (sign-up,
/// guest upgrade, password change), in the reader's words in every language:
/// the English one names the field it was ("validation error on password:
/// ...").
String? _fieldRefusal(String serverMessage, AppLocalizations l10n) {
  final message = serverMessage.toLowerCase();
  if (message.contains('password must be at least')) {
    return l10n.authSignupPasswordMinLength;
  }
  if (message.contains('password too long')) return l10n.authPasswordTooLong;
  if (message.contains('invalid email format')) return l10n.authEmailInvalid;
  return null;
}

String? _knownRefusal(String serverMessage, AppLocalizations l10n) {
  if (l10n.localeName.startsWith('en')) return null;
  return switch (serverMessage.toLowerCase()) {
    'invalid invite code' => l10n.errorInviteCodeInvalid,
    'invite expired' => l10n.authJoinExpired,
    'already a member of this group' ||
    'already a member' =>
      l10n.errorAlreadyMember,
    'permission denied' ||
    'admin access required' ||
    'not a member of this group' =>
      l10n.errorNoPermission,
    _ => null,
  };
}

String _sentenceCase(String message) {
  if (message.isEmpty) return message;
  return message[0].toUpperCase() + message.substring(1);
}
