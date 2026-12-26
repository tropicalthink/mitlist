import 'dart:io';

import 'package:dio/dio.dart';

import '../config/api_level.dart';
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
    // A guess limit (a spoken invite code, guest creation) can refuse even a
    // right code: say to wait, never that the code is wrong (D-79).
    if (error.code == 'rate_limited' ||
        error.cause?.response?.statusCode == 429) {
      // One address may be a whole dormitory or a phone carrier: whoever is
      // refused for the others there has tried once.
      if (error.code?.startsWith('guest creation limit') ?? false) {
        return l10n.errorManyFromHere;
      }
      return l10n.errorTooManyTries;
    }
    final behind = _oneIsBehind(error.cause?.response, l10n);
    if (behind != null) return behind;
    if (error.isEmailDown) return l10n.authEmailDown;
    final server = error.serverMessage;
    if (server != null && server.isNotEmpty) {
      final known = signupRefusalMessage(server, l10n) ??
          _fieldRefusal(server, l10n) ??
          serverMessageText(server, l10n) ??
          _knownRefusal(server, l10n);
      if (known != null) return known;
      // The server writes English. A reader of another language gets what
      // the refusal means instead of words they may not read (plans/068).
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

    final behind = _oneIsBehind(response, l10n);
    if (behind != null) return behind;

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
      if (statusCode == 429) return l10n.errorTooManyTries;
      if (statusCode == 400 || statusCode == 422) return l10n.errorCheckInput;
    }
  }

  if (error is SocketException) {
    return l10n.commonCheckConnection;
  }

  return l10n.errorGenericRetry;
}

/// The server refused something it does not know (no such route, a field it
/// cannot read) while the app and the server are not the same age: say which
/// one to update. Null for every other refusal, and when their ages match.
String? _oneIsBehind(Response<dynamic>? response, AppLocalizations l10n) {
  if (response == null || ServerFit.current == ServerFit.match) return null;
  final body = response.data;
  final unknown = switch (response.statusCode) {
    405 => true,
    // Our own "not found" is JSON; a missing route's is plain text.
    404 => body is! Map,
    400 => body is Map && '${body['message']}' == 'invalid request body',
    _ => false,
  };
  if (!unknown) return null;
  return ServerFit.current == ServerFit.serverOlder
      ? l10n.errorServerOlder
      : l10n.errorAppOlder;
}

/// A failed sync's stored reason (`OutboxOp.lastError`: the server's words
/// or [ApiErrorMapper.fromDio]'s English) in the reader's language. Outside
/// English a reason with no translation reads as a plain failure.
String syncErrorText(String stored, AppLocalizations l10n) {
  final known = serverMessageText(stored, l10n);
  if (known != null) return known;
  final mapped = switch (stored.trim()) {
    'Not found.' => l10n.errorNotFound,
    "You don't have permission to do that." => l10n.errorNoPermission,
    'That already exists.' => l10n.errorConflict,
    'Your session expired. Please sign in again.' => l10n.errorSignInAgain,
    'Invalid request' ||
    'Please check your input and try again.' =>
      l10n.errorCheckInput,
    'Too many requests. Please wait a moment.' => l10n.errorTooManyTries,
    'Something went wrong on our end. Please try again.' =>
      l10n.errorServerHiccup,
    'Request timed out. Please check your connection.' ||
    'Network error. Please check your connection.' =>
      l10n.commonCheckConnection,
    'This network wants you to sign in first.' => l10n.errorWifiSignIn,
    _ => null,
  };
  if (mapped != null) return mapped;
  return l10n.localeName.startsWith('en') ? stored : l10n.errorGenericRetry;
}

/// The server's refusals a person can act on, in the reader's language; null
/// for any other message. Matched on the server's English, which does not
/// change between releases (backend handlers and pkg/validation).
String? serverMessageText(String serverMessage, AppLocalizations l10n) {
  final m = serverMessage.toLowerCase();
  if (m.contains('invalid email or password')) {
    return l10n.errorWrongEmailOrPassword;
  }
  if (m.contains('email already registered') ||
      m.contains('email is not available')) {
    return l10n.authSignupEmailTaken;
  }
  if (m.contains('invalid email format')) return l10n.errorEmailInvalid;
  if (m.contains('password must be at least')) {
    return l10n.authSignupPasswordMinLength;
  }
  if (m.contains('incorrect current password')) {
    return l10n.errorCurrentPasswordWrong;
  }
  if (m.contains('invalid or expired verification code')) {
    return l10n.authVerifyInvalid;
  }
  if (m.contains('too many attempts')) return l10n.errorTooManyTries;
  if (m.contains('invalid invite code')) return l10n.errorInviteInvalid;
  if (m.contains('invite expired')) return l10n.authJoinExpired;
  if (m.contains('already a member')) return l10n.errorAlreadyMember;
  if (m.contains('only member of')) return l10n.errorLeaveLastMember;
  if (m.contains('last admin')) return l10n.errorLastAdmin;
  if (m.contains('household currency can only change')) {
    return l10n.errorCurrencyLocked;
  }
  if (m.contains('admin access required')) return l10n.errorNoPermission;
  if (m.contains('account is inactive')) return l10n.errorAccountInactive;
  if (m.contains('guest accounts are disabled')) {
    return l10n.errorGuestsDisabled;
  }
  if (m.contains('password sign-in is disabled')) {
    return l10n.errorPasswordSignInDisabled;
  }
  return null;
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
