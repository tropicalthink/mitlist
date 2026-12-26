import 'dart:convert';
import 'dart:math' show Random;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:logger/logger.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../config/api_config.dart';
import '../models/auth_models.dart';
import '../models/pending_oauth.dart';
import 'api_client.dart';
import 'api_error_mapper.dart';
import 'app_check_service.dart';
import 'turnstile_service.dart';
import 'early_answers.dart';
import 'fcm_service.dart';
import 'first_home.dart' show ColdStartLines;
import 'pending_guest_conversion.dart';
import 'push_subscription_service.dart';
import 'token_store.dart';
import 'widgets/widget_credential_provisioner.dart';
import 'dio_platform.dart';
import 'token_refresh_coordinator.dart';

/// Wipes this device's local data: the Drift caches, queued writes, cached
/// HTTP answers and home screen widgets. With [keepQueuedWrites], a database
/// that still holds queued writes is kept whole, for the same account to send
/// after signing back in.
typedef LocalDataWipe = Future<void> Function({required bool keepQueuedWrites});

/// Whether the server refused a request over a field it does not know: a
/// self-hosted server older than the field (v1.0.5 decodes bodies strictly)
/// answers it with this 400 and applies nothing, so the caller may send the
/// request again without the newer field.
/// A 400 naming [field] as the one the server would not take.
bool _refusedField(DioException e, String field) {
  final data = e.response?.data;
  return e.response?.statusCode == 400 && data is Map && data['field'] == field;
}

bool refusedUnknownField(DioException e) {
  final data = e.response?.data;
  return e.response?.statusCode == 400 &&
      data is Map &&
      // v1.0.5's own handlers say the first, its shared decoder the second.
      (data['message'] == 'invalid request body' ||
          data['message'] == 'invalid JSON body');
}

/// A guest was made, but someone signed in to their own account while the
/// answer was on its way: theirs is the session, and the guest is dropped.
class SessionSuperseded implements Exception {
  const SessionSuperseded();
}

/// The server predates GET /auth/me/export (v1.0.5 and older): it cannot
/// export everything yet, which is not something the person did wrong.
class DataExportUnsupported implements Exception {
  const DataExportUnsupported();
}

/// Authentication service for managing user authentication.
///
/// This service handles:
/// - User registration
/// - User login
/// - Token refresh
/// - Logout
/// - Password reset
/// - User profile management
class AuthService {
  static const _installIdKey = 'mitlist_install_id';

  /// Whose local data this device holds: the server and user id of the
  /// session that wrote it. A session for anyone else wipes it first.
  static const localDataOwnerKey = 'local_data_owner';
  final Dio _dio;
  final Logger _logger = Logger();
  final SharedPreferences _prefs;
  final TokenStore _tokenStore;
  final AppCheckTokenProvider _appCheck;
  final TurnstileTokenProvider _turnstile;

  /// Stops this device's push for the session that is ending.
  final Future<void> Function() _endDevicePush;

  void _logFailure(String operation, DioException error) {
    if (!kDebugMode) return;
    _logger.e(
        '$operation failed (status: ${error.response?.statusCode}, type: ${error.type})');
  }

  /// Wipes the local data when a session ends or another account's starts.
  final LocalDataWipe? _wipeLocalData;

  AuthService._(this._dio, this._prefs, this._tokenStore,
      {LocalDataWipe? wipeLocalData,
      AppCheckTokenProvider? appCheck,
      TurnstileTokenProvider? turnstile,
      Future<void> Function()? endDevicePush})
      : _wipeLocalData = wipeLocalData,
        _endDevicePush = endDevicePush ?? FcmService.endSession,
        _appCheck = appCheck ?? FirebaseAppCheckService.instance,
        _turnstile = turnstile ?? TurnstileService.instance;

  /// Test-only constructor that accepts all dependencies directly.
  @visibleForTesting
  AuthService.forTest(
    Dio dio,
    SharedPreferences prefs,
    TokenStore tokenStore, {
    LocalDataWipe? wipeLocalData,
    AppCheckTokenProvider? appCheck,
    TurnstileTokenProvider? turnstile,
    Future<void> Function()? endDevicePush,
  }) : this._(dio, prefs, tokenStore,
            wipeLocalData: wipeLocalData,
            appCheck: appCheck,
            turnstile: turnstile,
            endDevicePush: endDevicePush);

  static Future<AuthService> create([Ref? ref]) async {
    final prefs = await SharedPreferences.getInstance();
    final dio = resolveDio(ref);
    final store = SecureTokenStore.shared;
    await store.migrateFromPrefs(prefs);
    await _attachInstallIdentity(dio, prefs);
    return AuthService._(dio, prefs, store);
  }

  /// Creates an [AuthService] wired to wipe the local Drift database on logout.
  static Future<AuthService> createWithWipe({
    Ref? ref,
    required LocalDataWipe wipeLocalData,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final dio = resolveDio(ref);
    final store = SecureTokenStore.shared;
    await store.migrateFromPrefs(prefs);
    await _attachInstallIdentity(dio, prefs);
    return AuthService._(dio, prefs, store, wipeLocalData: wipeLocalData);
  }

  static Future<void> _attachInstallIdentity(
      Dio dio, SharedPreferences prefs) async {
    var installId = prefs.getString(_installIdKey);
    if (installId == null || installId.isEmpty) {
      installId = const Uuid().v4();
      await prefs.setString(_installIdKey, installId);
    }
    dio.options.headers['X-Mitlist-Install-ID'] = installId;
  }

  /// Registers a new user.
  ///
  /// Registration normally creates no session until email ownership is
  /// proven. A server without an email provider signs the account in at once
  /// and answers with tokens; those are saved here exactly as [login] saves
  /// them, and the result carries them in [RegistrationResult.session].
  Future<RegistrationResult> register(
    RegisterRequest request, {
    bool rememberMe = true,
  }) async {
    try {
      final body = {...request.toJson(), ..._rememberField(rememberMe)};
      // What a server from before invite-only sign-up and Remember me
      // (v1.0.5) accepts. It lets anyone sign up, so the invite is not
      // needed there.
      final olderBody = RegisterRequest(
        email: request.email,
        password: request.password,
        firstName: request.firstName,
        lastName: request.lastName,
      ).toJson();
      Response<dynamic> response;
      try {
        response = await _dio.post('/auth/register', data: body);
      } on DioException catch (e) {
        if (body.length == olderBody.length || !refusedUnknownField(e)) {
          rethrow;
        }
        response = await _dio.post('/auth/register', data: olderBody);
      }

      final result = RegistrationResult.fromJson(response.data);
      final session = result.session;
      if (session != null) {
        await _saveTokens(session, persistSession: rememberMe);
      }
      return result;
    } on DioException catch (e) {
      _logFailure('Registration', e);
      throw apiException(e);
    }
  }

  /// Only a web session lives in a cookie the server sets, so only the web
  /// asks the server to remember it, on every way of signing in. An older
  /// self-hosted server answers a field it does not know with a 400.
  static Map<String, Object> _rememberField(bool rememberMe) =>
      ApiConfig.isWeb ? {'remember_me': rememberMe} : const {};

  /// The answer of a server that does not know [_rememberField]'s field.
  static bool _refusedRememberField(DioException e) =>
      ApiConfig.isWeb && refusedUnknownField(e);

  /// Proves an address with an emailed code. Pass the [claim] the sign-up or
  /// sign-in answered with, so the code proves that
  /// claim and no other; a code from an email link comes without one.
  Future<TokenPair> verifyEmail(
    String token, {
    bool rememberMe = true,
    String? claim,
  }) async {
    try {
      final response = await _dio.post(
        '/auth/verify-email',
        data: {
          'token': token,
          if (claim != null) 'claim': claim,
          ..._rememberField(rememberMe),
        },
      );
      final tokenPair = TokenPair.fromJson(response.data);
      await _saveTokens(tokenPair, persistSession: rememberMe);
      return tokenPair;
    } on DioException catch (e) {
      _logFailure('Email verification', e);
      throw apiException(e);
    }
  }

  /// Asks for a new code for the [claim] this screen made, and no other
  /// claim on the address.
  Future<void> resendEmailVerification(String email, {String? claim}) async {
    try {
      await _dio.post(
        '/auth/verify-email/resend',
        data: {'email': email, if (claim != null) 'claim': claim},
      );
    } on DioException catch (e) {
      _logFailure('Email verification resend', e);
      throw apiException(e);
    }
  }

  /// Logs in a user.
  ///
  /// Returns a [TokenPair] with access and refresh tokens.
  Future<TokenPair> login(
    LoginRequest request, {
    bool rememberMe = true,
  }) async {
    try {
      final response = await _dio.post(
        '/auth/login',
        data: {
          ...request.toJson(),
          ..._rememberField(rememberMe),
        },
      );

      final tokenPair = TokenPair.fromJson(response.data);
      await _saveTokens(tokenPair, persistSession: rememberMe);
      return tokenPair;
    } on DioException catch (e) {
      _logFailure('Login', e);
      throw apiException(e);
    }
  }

  /// Refreshes the access token using a refresh token.
  ///
  /// Returns a new [TokenPair] with updated tokens.
  Future<TokenPair> refreshToken(String refreshToken) async {
    try {
      final response = await _dio.post(
        '/auth/token/refresh',
        data: {'refresh_token': refreshToken},
      );

      final tokenPair = TokenPair.fromJson(response.data);
      await _saveTokens(
        tokenPair,
        persistSession: _prefs.getBool(ApiConfig.persistSessionKey) ?? true,
      );
      return tokenPair;
    } on DioException catch (e) {
      _logFailure('Token refresh', e);
      throw apiException(e);
    }
  }

  /// Logs out the current user.
  ///
  /// Clears all stored tokens and user data.
  Future<void> logout() async {
    final accessToken = await _tokenStore.getAccessToken();
    final refreshToken = await _tokenStore.getRefreshToken();
    final cleanupDio = Dio(BaseOptions(
      baseUrl: '${ApiConfig.baseUrl}${ApiConfig.apiPrefix}',
      connectTimeout: const Duration(seconds: 3),
      receiveTimeout: const Duration(seconds: 3),
      sendTimeout: const Duration(seconds: 3),
      headers: {
        'Content-Type': 'application/json',
        if (ApiConfig.isWeb) 'X-Mitlist-Client': 'web',
        if (accessToken != null)
          ApiConfig.authorizationHeader:
              '${ApiConfig.authorizationPrefix}$accessToken',
      },
    ));
    configureDioForPlatform(cleanupDio);
    if (ApiConfig.isWeb) await _prefs.setBool(_signOutPendingKey, true);
    try {
      await Future.wait<void>([
        FcmService.unregisterToken(cleanupDio),
        // Home screen widgets stop working on this device (plans/047).
        WidgetCredentialProvisioner.revokeOnSignOut(cleanupDio),
        PushSubscriptionService(_tokenStore).unsubscribe(),
        if (refreshToken != null || ApiConfig.isWeb)
          cleanupDio.post<void>('/auth/logout', data: {
            'refresh_token': refreshToken ?? ''
          }).then((_) => _prefs.remove(_signOutPendingKey)),
      ]).timeout(const Duration(seconds: 4));
    } on DioException catch (e) {
      _logFailure('Logout cleanup', e);
    } catch (e) {
      if (kDebugMode) _logger.e('Logout cleanup failed (${e.runtimeType})');
    } finally {
      cleanupDio.close(force: true);
      // What was typed on the first screen before signing in is not the next
      // person's either.
      await ColdStartLines.done();
      // Nor is a scan left in the middle of its check.
      for (final key in _prefs.getKeys().toList()) {
        if (key.startsWith(ApiConfig.unfinishedScanPrefix)) {
          await _prefs.remove(key);
        }
      }
      await clearLocalSession();
    }
  }

  /// Ends this device's session locally. A database that still holds queued
  /// writes stays, so the same person signing back in still sends them;
  /// anyone else's sign-in wipes it first ([_claimLocalData]).
  Future<void> clearLocalSession() => _endSession(keepQueuedWrites: true);

  /// The server ended this session, the person did not. A guest has no
  /// account to sign in to, so their name is kept until someone signs in
  /// here: the first screen tells them the ways back ([lostGuestName]).
  Future<void> sessionRefused() async {
    final me = cachedMe;
    await clearLocalSession();
    await _rememberLostGuest(me);
  }

  Future<void> _rememberLostGuest(User? me) async {
    if (me == null || !me.isGuest || !me.hasName) return;
    final name = me.firstName.trim();
    if (name.isNotEmpty) await _prefs.setString(_lostGuestKey, name);
  }

  /// web/invite_page.js reads it too, for the name on the next invite.
  static const _lostGuestKey = 'lost_guest_name';

  /// The guest who was here until the server ended their session.
  String? get lostGuestName => _prefs.getString(_lostGuestKey);

  Future<void> _endSession({required bool keepQueuedWrites}) async {
    try {
      await _endDevicePush().timeout(const Duration(seconds: 2));
    } catch (e) {
      if (kDebugMode) _logger.e('Ending push failed (${e.runtimeType})');
    }
    await _clearTokens();
    if (_wipeLocalData != null) {
      try {
        await _wipeLocalData(keepQueuedWrites: keepQueuedWrites);
      } catch (e) {
        if (kDebugMode) {
          _logger.e('Failed to wipe local database (${e.runtimeType})');
        }
      }
    }
  }

  /// Requests a password reset for the given email.
  Future<void> requestPasswordReset(String email) async {
    try {
      await _dio.post(
        '/auth/password-reset',
        data: {'email': email},
      );
    } on DioException catch (e) {
      _logFailure('Password reset request', e);
      throw apiException(e);
    }
  }

  /// Confirms a password reset with the given token and new password.
  ///
  /// The emailed code proved the address, so the server answers with a
  /// session and this saves it exactly like a login does, honouring
  /// [rememberMe]. Callers flip auth state afterwards rather than sending the
  /// person to type the password they just chose.
  Future<TokenPair> confirmPasswordReset(
    String token,
    String newPassword, {
    bool rememberMe = true,
  }) async {
    final body = {'token': token, 'new_password': newPassword};
    try {
      Response<dynamic> response;
      try {
        response = await _dio.post(
          '/auth/password-reset/confirm',
          data: {...body, ..._rememberField(rememberMe)},
        );
      } on DioException catch (e) {
        // A server from before the reset took Remember me refuses the field
        // before it reads the code, so the code is still good without it.
        if (!_refusedRememberField(e)) rethrow;
        response = await _dio.post('/auth/password-reset/confirm', data: body);
      }
      final tokenPair = TokenPair.fromJson(response.data);
      await _saveTokens(tokenPair, persistSession: rememberMe);
      return tokenPair;
    } on DioException catch (e) {
      _logFailure('Password reset confirmation', e);
      throw apiException(e);
    }
  }

  /// Completes an OAuth callback exchange and stores the issued session.
  Future<TokenPair> completeOAuthCallback({
    required String provider,
    required String code,
    required String redirectUri,
    required String state,
    String? idToken,
    bool rememberMe = true,
  }) async {
    try {
      final response = await _dio.post(
        '/oauth/$provider/callback',
        data: {
          'code': code,
          'redirect_uri': redirectUri,
          'state': state,
          if (idToken != null && idToken.isNotEmpty) 'id_token': idToken,
          ..._rememberField(rememberMe),
        },
      );
      final tokenPair = TokenPair.fromJson(response.data);
      await _saveTokens(tokenPair, persistSession: rememberMe);
      return tokenPair;
    } on DioException catch (e) {
      _logFailure('OAuth callback', e);
      throw apiException(e);
    }
  }

  Future<TokenPair> exchangeOAuthHandoff(
    String code, {
    required bool rememberMe,
  }) async {
    try {
      final response = await _dio.post('/oauth/handoff/exchange',
          data: {'code': code, ..._rememberField(rememberMe)});
      final pair = TokenPair.fromJson(response.data);
      await _saveTokens(pair, persistSession: rememberMe);
      return pair;
    } on DioException catch (e) {
      _logFailure('OAuth handoff exchange', e);
      throw apiException(e);
    }
  }

  /// A code that signs this person in on another device, once, and until when.
  Future<({String code, DateTime until})> openHandover() async {
    try {
      final response = await _dio.post('/auth/handover');
      return (
        code: response.data['code'] as String,
        until: DateTime.parse(response.data['expires_at'] as String),
      );
    } on DioException catch (e) {
      _logFailure('Hand-over', e);
      throw apiException(e);
    }
  }

  /// Whether the code this person asked for was used.
  Future<bool> handoverTaken(String code) async {
    try {
      final response =
          await _dio.post('/auth/handover/taken', data: {'code': code});
      final taken = response.data['taken'] == true;
      if (taken) await _knowElsewhere(cachedMe?.id);
      return taken;
    } on DioException catch (e) {
      throw apiException(e);
    }
  }

  /// Whose [code] it is. Spends nothing.
  Future<HandoverView> lookAtHandover(String code) async {
    try {
      final response =
          await _dio.post('/auth/handover/look', data: {'code': code});
      return HandoverView.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw apiException(e);
    }
  }

  /// Spends [code] and signs its person in here.
  Future<TokenPair> takeHandover(String code, {bool rememberMe = true}) async {
    try {
      final response = await _dio.post('/auth/handover/take',
          data: {'code': code, ..._rememberField(rememberMe)});
      final pair = TokenPair.fromJson(response.data);
      await _saveTokens(pair, persistSession: rememberMe);
      await _knowElsewhere(cachedMe?.id);
      return pair;
    } on DioException catch (e) {
      _logFailure('Hand-over', e);
      throw apiException(e);
    }
  }

  static const _elsewhereKey = 'signed_in_elsewhere';

  Future<void> _knowElsewhere(String? userId) async {
    if (userId != null) await _prefs.setString(_elsewhereKey, userId);
  }

  /// Whether another device can still tell who this person is: a hand-over
  /// went from or to this one, and the others were not signed out since.
  bool get isKnownElsewhere =>
      cachedMe != null && _prefs.getString(_elsewhereKey) == cachedMe!.id;

  /// Ends every other session of this person; this device stays signed in.
  Future<void> signOutOthers() async {
    try {
      final refresh = await _tokenStore.getRefreshToken();
      await _dio.post('/auth/sign-out-others', data: {
        if (refresh != null && refresh.isNotEmpty) 'refresh_token': refresh,
      });
      await _prefs.remove(_elsewhereKey);
    } on DioException catch (e) {
      _logFailure('Sign out others', e);
      throw apiException(e);
    }
  }

  /// Finishes upgrading the signed-in guest with the provider account a link
  /// round-trip verified. The server accepts [code] only from the guest who
  /// started the link, and answers with the upgraded account's first pair.
  Future<TokenPair> completeOAuthLink(String code) async {
    try {
      final response =
          await _dio.post('/auth/oauth-link/complete', data: {'code': code});
      final pair = TokenPair.fromJson(response.data);
      await _saveTokens(pair, persistSession: true);
      return pair;
    } on DioException catch (e) {
      _logFailure('OAuth link completion', e);
      throw apiException(e);
    }
  }

  /// Mints the one-time token that turns a provider round-trip into an
  /// upgrade of the current guest account rather than a fresh sign-in.
  Future<String> createOAuthLinkToken() async {
    try {
      final response = await _dio.post('/auth/oauth-link');
      return response.data['link_token'] as String;
    } on DioException catch (e) {
      _logFailure('OAuth link token', e);
      throw apiException(e);
    }
  }

  /// Records the provider round-trip this device is starting and returns the
  /// app state to send with it. Only a callback that carries it back is this
  /// device's own. A newer start replaces an abandoned one.
  Future<String> startPendingOAuth({
    required bool link,
    required bool rememberMe,
  }) async {
    final random = Random.secure();
    final appState = base64Url
        .encode(List<int>.generate(24, (_) => random.nextInt(256)))
        .replaceAll('=', '');
    final pending =
        PendingOAuth(appState: appState, link: link, rememberMe: rememberMe);
    await _prefs.setString(
        ApiConfig.pendingOAuthKey, jsonEncode(pending.toJson()));
    return appState;
  }

  /// The round-trip this device started and has not finished, if any.
  PendingOAuth? get pendingOAuth {
    final raw = _prefs.getString(ApiConfig.pendingOAuthKey);
    if (raw == null) return null;
    try {
      return PendingOAuth.fromJson(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  /// Forgets the round-trip this device was waiting on once it has ended.
  Future<void> clearPendingOAuth() async {
    await _prefs.remove(ApiConfig.pendingOAuthKey);
  }

  /// Parks the post-sign-in destination before handing off to a browser
  /// OAuth flow. Null or empty clears any earlier one, so a plain sign-in
  /// never inherits a stale invite.
  Future<void> setPendingOAuthNavigation(String? path) async {
    if (path == null || path.isEmpty) {
      await _prefs.remove(ApiConfig.pendingOAuthNavigationKey);
      return;
    }
    await _prefs.setString(ApiConfig.pendingOAuthNavigationKey, path);
  }

  /// Returns and clears the parked post-sign-in destination.
  Future<String?> consumePendingOAuthNavigation() async {
    final path = _prefs.getString(ApiConfig.pendingOAuthNavigationKey);
    await _prefs.remove(ApiConfig.pendingOAuthNavigationKey);
    return path;
  }

  /// Creates a guest account.
  ///
  /// Returns a [TokenPair] with access and refresh tokens.
  ///
  /// [firstName], [language] and [timeZone] go in the optional body a
  /// `guest_start` server takes (D-79); send them only to such a server.
  /// In a browser that remembered nobody, the start may have gone on before
  /// the server could say whose cookie it holds. Then that is asked first: a
  /// new guest's cookie would take the place of the person who is here, and
  /// a guest has no other way back in.
  Future<TokenPair> createGuest({
    bool rememberMe = true,
    String? inviteCode,
    String? firstName,
    String? language,
    String? timeZone,
  }) async {
    // Nobody asked for this account by name: a sign-in that goes through
    // while the answer is on its way wins ([SessionSuperseded]).
    final savedBefore = _sessionsSaved;
    final back = _cameBack ?? (_cookieUnasked ? await _whoseCookie() : null);
    _cameBack = null;
    if (back != null) return back;
    try {
      // Attestation is intentionally scoped to this unauthenticated, abuse-
      // sensitive endpoint. Both tokens are fetched immediately before the
      // request so expired ones are refreshed rather than cached in Dio
      // headers, and both are single-platform: App Check returns null on web,
      // Turnstile returns null everywhere else. The API accepts either.
      final appCheckToken = await _appCheck.getToken();
      final turnstileToken = await _turnstile.getToken();
      final invite = inviteCode?.trim();
      final body = <String, String>{
        if (firstName != null && firstName.trim().isNotEmpty)
          'first_name': firstName.trim(),
        if (language != null && language.isNotEmpty) 'language': language,
        if (timeZone != null && timeZone.isNotEmpty) 'time_zone': timeZone,
      };
      final response = await _dio.post(
        '/auth/guest',
        data: body.isEmpty ? null : body,
        // An invite-only server lets a new guest in only with a working
        // household invite.
        queryParameters: {
          if (invite != null && invite.isNotEmpty) 'invite_code': invite,
        },
        options: Options(
          headers: {
            if (appCheckToken != null && appCheckToken.isNotEmpty)
              'X-Firebase-AppCheck': appCheckToken,
            if (turnstileToken != null && turnstileToken.isNotEmpty)
              'X-Mitlist-Turnstile': turnstileToken,
          },
        ),
      );

      final tokenPair = TokenPair.fromJson(response.data);
      await _saveTokens(tokenPair,
          persistSession: rememberMe,
          stillWanted: () => _sessionsSaved == savedBefore);
      return tokenPair;
    } on DioException catch (e) {
      _logFailure('Guest account creation', e);
      throw apiException(e);
    }
  }

  /// The start of this browser ended before the server said whether its
  /// cookie still stands for someone.
  bool _cookieUnasked = false;

  /// Who it stood for, once asked after the start, until they are taken in.
  TokenPair? _cameBack;

  /// Who a browser whose start ended before the server answered belongs to
  /// after all; null: nobody. They are signed in then, and [createGuest]
  /// answers with them.
  Future<User?> whoseBrowser() async {
    for (var wait = const Duration(seconds: 2); _cookieUnasked; wait *= 2) {
      try {
        _cameBack = await _whoseCookie();
      } on ApiException {
        if (wait > const Duration(seconds: 30)) return null;
        await Future<void>.delayed(wait);
      }
    }
    return _cameBack?.user;
  }

  /// Who the cookie stands for, signed in; null: nobody. Asked once for
  /// everyone who wants to know.
  Future<TokenPair?> _whoseCookie() =>
      _asking ??= _askWhoseCookie().whenComplete(() => _asking = null);
  Future<TokenPair?>? _asking;

  Future<TokenPair?> _askWhoseCookie() async {
    final outcome =
        await TokenRefreshCoordinator(_tokenStore, _dio).refreshDetailed();
    switch (outcome.type) {
      case TokenRefreshOutcomeType.transportError:
        throw apiException(DioException.connectionError(
            requestOptions: RequestOptions(path: '/auth/token/refresh'),
            reason: 'nobody said whose cookie this browser holds'));
      case TokenRefreshOutcomeType.authRejected:
        _cookieUnasked = false;
        return null;
      case TokenRefreshOutcomeType.success:
        _cookieUnasked = false;
        await _ownRestoredSession();
        return TokenPair(
          accessToken: outcome.tokenPair!.accessToken,
          refreshToken: outcome.tokenPair!.refreshToken,
          user: await getMe(),
          cameBack: true,
        );
    }
  }

  /// Gets the current user's profile.
  ///
  /// One request serves everyone who asks within [_meFreshFor]: at a cold
  /// start the session bootstrap, Home and the first visit to each tab all
  /// want the profile, and callers that arrive while it is in flight share
  /// that request.
  Future<User> getMe() {
    final fetched = _fetchedMe;
    if (fetched != null &&
        DateTime.now().difference(fetched.at) < _meFreshFor) {
      return Future.value(fetched.user);
    }
    final running = _meInFlight;
    if (running != null) return running;
    final request = _fetchMe();
    _meInFlight = request;
    request.whenComplete(() {
      if (identical(_meInFlight, request)) _meInFlight = null;
    }).ignore();
    return request;
  }

  static const _meFreshFor = Duration(minutes: 1);
  ({User user, DateTime at})? _fetchedMe;
  Future<User>? _meInFlight;

  /// How many edits of the profile have answered.
  int _meEdits = 0;

  Future<User> _fetchMe() async {
    final edits = _meEdits;
    try {
      final response = await _dio.get('/auth/me');
      final user = User.fromJson(response.data);
      // Asked before an edit that has answered since: the edit's is newer.
      if (edits != _meEdits) return user;
      // Keep the offline copy current so [cachedMe] never lags a rename or
      // verification the server already knows about.
      await _prefs.setString(ApiConfig.userDataKey, jsonEncode(user.toJson()));
      _fetchedMe = (user: user, at: DateTime.now());
      return user;
    } on DioException catch (e) {
      _logFailure('Get user', e);
      throw apiException(e);
    }
  }

  /// The signed-in user as last seen from the server, or null before any
  /// session was saved. Screens that only need the user's id (to label "you"
  /// in a balance or highlight a share) read this first and refresh via
  /// [getMe] in the background, so an offline launch paints cached data
  /// instead of waiting out a connect timeout or failing outright.
  User? get cachedMe {
    final raw = _prefs.getString(ApiConfig.userDataKey);
    if (raw == null) return null;
    try {
      return User.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// Updates the current user's profile.
  Future<User> updateMe(UpdateUserRequest request) async {
    try {
      final body = request.toJson();
      Response<dynamic> response;
      while (true) {
        try {
          response = await _dio.patch('/auth/me', data: body);
          break;
        } on DioException catch (e) {
          // A v1.0.5 server refuses the device's zone (no household time
          // zones yet) and an empty last name (a one-word name); the rest of
          // the change still applies there.
          if (body.containsKey('time_zone') && refusedUnknownField(e)) {
            body.remove('time_zone');
          } else if (body['last_name'] == '' && _refusedField(e, 'last_name')) {
            body.remove('last_name');
          } else {
            rethrow;
          }
        }
      }
      _fetchedMe = null;
      _meEdits++;
      final user = User.fromJson(response.data);
      // The saved copy too: a guest who gave their name was still told their
      // housemates saw the placeholder.
      await _prefs.setString(ApiConfig.userDataKey, jsonEncode(user.toJson()));
      return user;
    } on DioException catch (e) {
      _logFailure('Update user', e);
      throw apiException(e);
    }
  }

  /// Everything the signed-in person may take with them, as the JSON text
  /// the server sends (GET /auth/me/export).
  Future<String> exportMyData() async {
    try {
      final response = await _dio.get<String>(
        '/auth/me/export',
        options: Options(responseType: ResponseType.plain),
      );
      return response.data ?? '';
    } on DioException catch (e) {
      _logFailure('Export data', e);
      final status = e.response?.statusCode;
      if (status == 404 || status == 405) throw const DataExportUnsupported();
      throw apiException(e);
    }
  }

  /// Deletes the current user's account.
  Future<void> deleteMe() async {
    try {
      await _dio.delete('/auth/me');
    } on DioException catch (e) {
      _logFailure('Delete user', e);
      throw apiException(e);
    }
    // Everything signing out clears; queued writes too, since the account
    // they were for is gone.
    await _endSession(keepQueuedWrites: false);
  }

  /// Changes the current user's password.
  Future<void> changePassword(ChangePasswordRequest request) async {
    final email = cachedMe?.email ?? '';
    final rememberMe = _prefs.getBool(ApiConfig.persistSessionKey) ?? true;
    Future<bool> took() async =>
        await _signInIfItTook(email, request.newPassword,
            rememberMe: rememberMe) !=
        null;
    if (await took()) return;
    try {
      final response = await _dio.post(
        '/auth/change-password',
        data: request.toJson(),
      );
      final tokenPair = TokenPair.fromJson(response.data);
      await _saveTokens(tokenPair, persistSession: rememberMe);
    } on DioException catch (e) {
      _logFailure('Change password', e);
      _newPasswordUnanswered = e.response == null;
      if (await took()) return;
      throw apiException(e);
    }
  }

  /// Whether the server's answer to a new password was lost: it may have
  /// taken. See [_signInIfItTook].
  bool _newPasswordUnanswered = false;

  /// A new password ends every session of the account. When the server's
  /// answer was lost, so was the new session, and asking again would find the
  /// old one ended and sign the person out. So: is the old one over? Then it
  /// took, and what they just chose signs them back in. Null when it did not
  /// take, or the server cannot be asked.
  Future<TokenPair?> _signInIfItTook(String email, String password,
      {required bool rememberMe}) async {
    if (!_newPasswordUnanswered || email.isEmpty) return null;
    try {
      await _dio.get<Object?>('/auth/me',
          options: Options(extra: {noRefreshExtra: true}));
      _newPasswordUnanswered = false;
      return null;
    } on DioException catch (e) {
      if (e.response?.statusCode != 401) return null;
    }
    try {
      final pair = await login(LoginRequest(email: email, password: password),
          rememberMe: rememberMe);
      _newPasswordUnanswered = false;
      return pair;
    } on ApiException {
      return null;
    }
  }

  /// Converts a guest account to a full account. The answer's
  /// [TokenPair.claim] names the conversion: its emailed code proves that
  /// conversion and no other sign-up on the address.
  Future<TokenPair> convertGuest(
    ConvertGuestRequest request, {
    bool rememberMe = true,
  }) async {
    Future<TokenPair?> took() =>
        _signInIfItTook(request.email, request.password,
            rememberMe: rememberMe);
    final before = await took();
    if (before != null) return before;
    try {
      final response = await _dio.post(
        '/auth/guest/convert',
        data: request.toJson(),
      );

      final tokenPair = TokenPair.fromJson(response.data);
      await _saveTokens(tokenPair, persistSession: rememberMe);
      return tokenPair;
    } on DioException catch (e) {
      _logFailure('Convert guest', e);
      _newPasswordUnanswered = e.response == null;
      final after = await took();
      if (after != null) return after;
      throw apiException(e);
    }
  }

  /// Checks if the user is authenticated.
  Future<bool> isAuthenticated() async {
    final token = await _tokenStore.getAccessToken();
    return token != null;
  }

  /// Set while a browser's sign-out has not reached the server: its session
  /// is a cookie only the server can take away, so until it has, the cookie
  /// must not sign the person who left back in.
  static const _signOutPendingKey = 'sign_out_pending';

  /// Sends a sign-out that could not be sent when it happened. False while
  /// the server still cannot be reached.
  Future<bool> _finishSignOut() async {
    if (_prefs.getBool(_signOutPendingKey) != true) return true;
    try {
      await _dio.post<void>('/auth/logout', data: {'refresh_token': ''});
    } on DioException catch (e) {
      _logFailure('Finish sign-out', e);
      return false;
    }
    await _prefs.remove(_signOutPendingKey);
    return true;
  }

  /// Restores a persisted session, clearing non-persistent sessions on restart.
  Future<bool> bootstrapSession() async {
    final token = await _tokenStore.getAccessToken();
    if (token == null) {
      if (ApiConfig.isWeb) {
        if (!await _finishSignOut()) return false;
        final me = cachedMe;
        // The page asked that already, while the app was on its way.
        if (me == null && await EarlyAnswers.signedOut()) return false;
        final refresh = TokenRefreshCoordinator(_tokenStore, _dio,
                patience: me == null ? webVisitorPatience : null)
            .refreshDetailed()
            .then((outcome) async {
          if (outcome.type == TokenRefreshOutcomeType.success) {
            await _ownRestoredSession();
          }
          return outcome.type;
        });
        // The web keeps its session in a cookie that only the server can
        // vouch for. Unreachable is not "signed out": with a remembered
        // account on this browser, open on the cached data, and the first
        // request back online refreshes the session (or ends it if the
        // server refuses). A line that only hangs gets [webSessionPatience];
        // the answer still counts when it comes.
        final remembered =
            me != null && _prefs.getBool(ApiConfig.persistSessionKey) != false;
        final outcome = remembered && _prefs.containsKey(localDataOwnerKey)
            ? await refresh.timeout(webSessionPatience,
                onTimeout: () => TokenRefreshOutcomeType.transportError)
            : await refresh;
        if (outcome == TokenRefreshOutcomeType.transportError) {
          _cookieUnasked = !remembered;
          return remembered;
        }
        if (outcome == TokenRefreshOutcomeType.authRejected) {
          await _rememberLostGuest(me);
        }
        return outcome == TokenRefreshOutcomeType.success;
      }
      return false;
    }

    // Every saved session records whether to remember it. No record means
    // the tokens outlived the install that saved them: the iOS Keychain
    // survives an uninstall, the preferences do not.
    if (_prefs.getBool(ApiConfig.persistSessionKey) != true) {
      await _clearTokens();
      return false;
    }

    // A session from before local data had an owner owns what it wrote.
    if (!_prefs.containsKey(localDataOwnerKey)) {
      await _prefs.setString(localDataOwnerKey, _ownerOf(token));
    }
    return true;
  }

  /// How long a browser that remembers who is signed in waits for the server
  /// to say so before it opens on what it has.
  static const webSessionPatience = Duration(milliseconds: 2500);

  /// The same for a browser that knows nobody: past it, nobody is signed in.
  /// Comes on top of [ApiConfig.connectTimeout], as browsers count.
  static const webVisitorPatience = Duration(seconds: 2);

  /// The cookie's session owns the local data from here; another account's is
  /// wiped first, as a sign-in would. Without an owner the first token this
  /// session saves would wipe its own queued writes.
  Future<void> _ownRestoredSession() async {
    final restored = await _tokenStore.getAccessToken();
    if (restored == null) return;
    final owner = _ownerOf(restored);
    if (_prefs.containsKey(localDataOwnerKey)) {
      await _claimLocalData(owner);
    } else {
      // As on a native restore: a session from before local data had an owner
      // owns what it wrote.
      await _prefs.setString(localDataOwnerKey, owner);
    }
  }

  /// Who the local data belongs to while [localDataOwnerKey]'s session is
  /// live, or belonged to when it ended.
  String? get localDataOwner => _prefs.getString(localDataOwnerKey);

  /// The server and user a session's [accessToken] (a JWT whose subject is
  /// the user id) belongs to.
  static String _ownerOf(String accessToken) {
    String? subject;
    final parts = accessToken.split('.');
    if (parts.length == 3) {
      try {
        final claims = jsonDecode(
            utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
        if (claims is Map && claims['sub'] is String) subject = claims['sub'];
      } on FormatException {
        // Not in the expected format: nothing to read.
      }
    }
    return '${ApiConfig.baseUrl} ${subject ?? ''}';
  }

  /// Hands the local data to [owner] before their session is saved. Whatever
  /// another account (or an unknown one) left on this device goes first,
  /// queued writes included: they must never be shown to, or sent as,
  /// someone else.
  Future<void> _claimLocalData(String owner) async {
    if (_prefs.getString(localDataOwnerKey) == owner) return;
    await _clearAccountPrefs();
    await _wipeLocalData?.call(keepQueuedWrites: false);
    await _prefs.setString(localDataOwnerKey, owner);
  }

  /// Gets the stored access token.
  Future<String?> getAccessToken() async {
    return _tokenStore.getAccessToken();
  }

  /// Sessions saved, or about to be, in this run of the app.
  int _sessionsSaved = 0;
  Future<void> _lastSave = Future.value();

  /// Saves a session, one at a time: two answers at once must not leave one
  /// account's tokens beside the other's data. With [stillWanted] false when
  /// its turn comes, nothing is saved and [SessionSuperseded] is thrown.
  Future<void> _saveTokens(
    TokenPair tokenPair, {
    required bool persistSession,
    bool Function()? stillWanted,
  }) {
    if (stillWanted == null) _sessionsSaved++;
    final save = _lastSave.then((_) {
      if (stillWanted != null && !stillWanted()) {
        throw const SessionSuperseded();
      }
      return _writeSession(tokenPair, persistSession: persistSession);
    });
    _lastSave = save.then((_) {}, onError: (Object _) {});
    return save;
  }

  Future<void> _writeSession(
    TokenPair tokenPair, {
    required bool persistSession,
  }) async {
    _fetchedMe = null;
    await _claimLocalData(_ownerOf(tokenPair.accessToken));
    if ((ApiConfig.isWeb || !persistSession) &&
        _tokenStore is SecureTokenStore) {
      await _tokenStore.saveEphemeral(
        accessToken: tokenPair.accessToken,
        refreshToken: tokenPair.refreshToken,
      );
    } else {
      await _tokenStore.save(
        accessToken: tokenPair.accessToken,
        refreshToken: tokenPair.refreshToken,
      );
    }
    await _prefs.setBool(ApiConfig.persistSessionKey, persistSession);
    // This session's cookie replaced the one left to take away.
    await _prefs.remove(_signOutPendingKey);
    await _prefs.remove(_lostGuestKey);
    if (tokenPair.user != null) {
      await _prefs.setString(
        ApiConfig.userDataKey,
        jsonEncode(tokenPair.user!.toJson()),
      );
    }
  }

  /// Clears all stored tokens, user data, and user-specific UI preferences.
  Future<void> _clearTokens() async {
    _fetchedMe = null;
    _cameBack = null;
    await _tokenStore.clear();
    await _prefs.remove(ApiConfig.persistSessionKey);
    await _prefs.remove(ApiConfig.pendingOAuthKey);
    await _clearAccountPrefs();
  }

  /// The signed-in user's profile and their UI preferences.
  Future<void> _clearAccountPrefs() async {
    await _prefs.remove(ApiConfig.userDataKey);
    // The retired Home checklist's per-household state (D-79), left on
    // devices that had it, and a guest's pending email upgrade.
    for (final key in _prefs.getKeys()) {
      if (key.startsWith('hub_quick_start_') ||
          key.startsWith(PendingGuestConversion.keyPrefix)) {
        await _prefs.remove(key);
      }
    }
    await _prefs.remove('chores_filter_me');
    await _prefs.remove('calendar_view_mode');
  }
}
