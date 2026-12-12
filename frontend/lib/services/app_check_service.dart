import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';

import '../config/app_check_config.dart';
import 'fcm_service.dart';
import 'guest_check.dart';

/// Supplies an App Check token for requests that need abuse protection.
abstract interface class AppCheckTokenProvider {
  Future<String?> getToken();
}

/// App Check integration used by guest account creation.
///
/// It is intentionally a small provider rather than a Dio interceptor: guest
/// creation is the only unauthenticated endpoint that currently needs this
/// attestation, and a token is fetched immediately before that request.
class FirebaseAppCheckService implements AppCheckTokenProvider {
  FirebaseAppCheckService._();

  static final FirebaseAppCheckService instance = FirebaseAppCheckService._();
  static final Logger _log = Logger();

  static Future<bool>? _activation;
  static bool _active = false;
  static String? _activationError;

  /// Activates App Check once. Calling this is safe when Firebase is absent:
  /// self-hosted/debug builds simply remain Firebase-free.
  static Future<bool> initialize() async {
    if (!AppCheckConfig.enabled) return false;
    if (_active) return true;
    final inFlight = _activation;
    if (inFlight != null) return inFlight;

    final attempt = _activate();
    _activation = attempt;
    try {
      return await attempt;
    } finally {
      // Configuration may be corrected or a transient provider failure may
      // clear while the app remains open. Preserve only successful activation.
      if (!_active) _activation = null;
    }
  }

  static Future<bool> _activate() async {
    final configError = AppCheckConfig.configurationError;
    if (configError != null) {
      _activationError = configError;
      _log.w('Firebase App Check is enabled but not configured: $configError');
      return false;
    }

    try {
      // Native config only: google-services.json / GoogleService-Info.plist.
      // Web never reaches here — AppCheckConfig.enabled is false there — so no
      // providerWeb is registered and no Firebase web options are needed.
      // The same initialisation main starts after the first frame.
      if (!await FcmService.ensureFirebaseCore() && Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }

      await FirebaseAppCheck.instance.activate(
        providerAndroid: kDebugMode
            ? const AndroidDebugProvider()
            : const AndroidPlayIntegrityProvider(),
        providerApple: kDebugMode
            ? const AppleDebugProvider()
            : const AppleAppAttestWithDeviceCheckFallbackProvider(),
      );
      _active = true;
      _activationError = null;
      return true;
    } catch (error) {
      _activationError = error.toString();
      _log.w('Firebase App Check activation failed: $error');
      return false;
    }
  }

  @override
  Future<String?> getToken() async {
    if (!AppCheckConfig.enabled) return null;
    if (!await initialize() || !_active) {
      throw GuestCheckException(
        GuestCheckFailure.notConfigured,
        'Firebase App Check is not configured for this build'
        '${_activationError == null ? '' : ': $_activationError'}',
      );
    }

    try {
      // This token is sent to mitlist's Go API rather than a Firebase product.
      // Firebase recommends limited-use tokens for sensitive non-Firebase
      // backends. The API currently verifies authenticity and expiry; it does
      // not claim server-side replay consumption.
      final token = await FirebaseAppCheck.instance.getLimitedUseToken();
      if (token.isEmpty) {
        throw const GuestCheckException(
          GuestCheckFailure.failed,
          'App Check returned an empty token',
        );
      }
      return token;
    } catch (error) {
      if (error is GuestCheckException) rethrow;
      _log.w('Firebase App Check token request failed: $error');
      throw const GuestCheckException(
        GuestCheckFailure.failed,
        'App Check token request failed',
      );
    }
  }
}
