import 'package:dio/dio.dart' show Options;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/api_level.dart';
import '../services/api_client.dart';
import '../services/response_cache_interceptor.dart';

/// Which sign-in methods the backend offers. `password` covers the whole
/// email + password surface: login, registration, reset and change-password.
/// `guest` is whether new guest accounts can be created at all.
/// `passwordReset` is whether a forgotten password can be reset by emailed
/// code; a server with no email provider cannot send one.
/// Who may create a new account on this server (`SIGNUP_MODE`): anyone,
/// only someone bringing a working household invite, or nobody. Sign-in is
/// never affected.
enum SignupMode { open, invite, closed }

typedef OAuthProviderAvailability = ({
  bool google,
  bool apple,
  bool password,
  bool guest,
  bool passwordReset,
  SignupMode signup,
});

/// Whether this server turns a new account away: [SignupMode.closed], or
/// [SignupMode.invite] when the person brought no invite code. Null when a
/// new account may be made (an invite-only server still checks the code).
SignupMode? signupRefusal(SignupMode mode, {required bool hasInvite}) =>
    switch (mode) {
      SignupMode.closed => SignupMode.closed,
      SignupMode.invite when !hasInvite => SignupMode.invite,
      _ => null,
    };

/// What to assume when the server cannot be asked: no OAuth buttons (they
/// would dead-end), but the password form, because a backend too old to
/// report the flag offers passwords unconditionally. No guest door: it is
/// the abuse-prone one, so it only opens when the server says so.
const OAuthProviderAvailability _unknownAvailability = (
  google: false,
  apple: false,
  password: true,
  guest: false,
  passwordReset: true,
  signup: SignupMode.open,
);

/// The server's answer to `/oauth/providers`: what it offers, sign-in
/// methods and a few features the app adapts to. Null when the server could
/// not be asked (offline with no saved copy) or answered something else.
final serverProvidersAnswerProvider = FutureProvider<Map<String, dynamic>?>((
  ref,
) async {
  final dio = ref.watch(dioProvider);
  try {
    final response = await dio.get('/oauth/providers');
    final data = response.data;
    final answer = data is Map ? data.cast<String, dynamic>() : null;
    if (response.extra[ResponseCacheInterceptor.fromCacheExtra] != true) {
      ref.read(_saidProvider).answer = answer;
    }
    ServerFit.current = ServerFit.of(answer);
    return answer;
  } catch (_) {
    return null;
  }
});

/// What the server itself answered to `/oauth/providers` in this run of the
/// app, not a copy saved in an earlier one.
class _Said {
  Map<String, dynamic>? answer;
  Future<Map<String, dynamic>>? asking;
}

final _saidProvider = Provider<_Said>((ref) {
  ref.watch(dioProvider); // Another server, another answer.
  return _Said();
});

/// Whether the server takes what [feature] names in its answer to
/// `/oauth/providers`: for a change that is given up, or goes out without
/// something for good, where it does not. What the app knows may be an answer
/// it saved before the server was updated, so only a yes is taken from that,
/// and a no from the server itself: the one it gave in this run, or with
/// [now] the one it gives now. Throws when it cannot be asked.
Future<bool> serverTakes(Ref ref, String feature, {bool now = false}) async {
  final known = await ref.read(serverProvidersAnswerProvider.future);
  if (known?[feature] == true) return true;
  final said = ref.read(_saidProvider);
  if (said.answer case final answer? when !now) return answer[feature] == true;
  final answer = await (said.asking ??= () async {
    try {
      final response = await ref.read(dioProvider).get('/oauth/providers',
          options: Options(
              extra: {ResponseCacheInterceptor.liveOnlyExtra: true},
              // One without even this route takes nothing.
              validateStatus: (status) =>
                  status == 404 ||
                  status != null && status >= 200 && status < 300));
      final data = response.data;
      return said.answer =
          data is Map ? data.cast<String, dynamic>() : const {};
    } finally {
      said.asking = null;
    }
  }());
  final takes = answer[feature] == true;
  // Updated meanwhile: the screens offer what it can do now. Not while the
  // answer is being read anyway: whoever waits for that read would wait for
  // good, as an answer thrown away is only read again when somebody new asks,
  // and the queue, which asks before it sends anything, asks no second time.
  if (takes && !ref.read(serverProvidersAnswerProvider).isLoading) {
    ref.invalidate(serverProvidersAnswerProvider);
  }
  return takes;
}

/// Whether the app or the server is behind the other.
final serverFitProvider = Provider<ServerFit>((ref) =>
    ServerFit.of(ref.watch(serverProvidersAnswerProvider).valueOrNull));

/// Fetches `/oauth/providers` so sign-in buttons and forms for methods the
/// server does not offer can be hidden instead of dead-ending at the backend.
final oauthProvidersProvider = FutureProvider<OAuthProviderAvailability>((
  ref,
) async {
  final data = await ref.watch(serverProvidersAnswerProvider.future);
  if (data == null) return _unknownAvailability;
  // Missing key: a backend that predates PASSWORD_AUTH_ENABLED.
  final password = data['password'] != false;
  return (
    google: data['google'] == true,
    apple: data['apple'] == true,
    password: password,
    // Missing key: a backend that predates GUEST_AUTH_ENABLED, which the
    // hosted service never ran with guests on anyway. Closed until told.
    guest: data['guest'] == true,
    // Missing key: a backend that predates the flag, where reset came with
    // passwords unconditionally.
    passwordReset: password && data['password_reset'] != false,
    // Missing key: a server from before SIGNUP_MODE, which is open.
    signup: switch (data['signup']) {
      'invite' => SignupMode.invite,
      'closed' => SignupMode.closed,
      _ => SignupMode.open,
    },
  );
});

/// Whether the server cannot send email at the moment (its provider refuses
/// or does not answer), for any address: sign-up, a forgotten password and
/// the email upgrade have to wait, so their screens say so and offer what
/// works. An older server never says it. A screen that depends on it calls
/// [EmailDown.askAgain] as it opens, since the first answer may be old.
final emailDownProvider = NotifierProvider<EmailDown, bool>(EmailDown.new);

class EmailDown extends Notifier<bool> {
  @override
  bool build() =>
      ref.watch(serverProvidersAnswerProvider).valueOrNull?['email_down'] ==
      true;

  /// Asks the server anew. Without an answer, what was known stays.
  Future<void> askAgain() async {
    try {
      final response = await ref.read(dioProvider).get('/oauth/providers');
      final data = response.data;
      if (data is Map) state = data['email_down'] == true;
    } catch (_) {}
  }

  /// The server just refused to send an email (`email_unavailable`).
  void refused() => state = true;
}

/// Whether the server offers any way to save a guest's account. Without one
/// nothing asks a guest to. Assumed until it answers.
final canSaveAccountProvider = Provider<bool>((ref) {
  final offered = ref.watch(oauthProvidersProvider).valueOrNull;
  return offered == null ||
      offered.google ||
      offered.apple ||
      (offered.password && !ref.watch(emailDownProvider));
});

/// What this server can do beyond sign-in. [email]: it can send email (an
/// email provider is set up); a self-host without one hides email
/// notifications. [pinwallReminderEdit]: a note's edit may set, move or
/// clear its reminder; an older server refuses the field, so the editor
/// offers it only when told. [memberStay]: a member can be given a last day
/// in the household (D-62); an older server has no such route.
/// [mealPlanEntries]: a planned meal can be leftovers or eating out (kind and
/// note); an older server refuses them. Null when the server could not be
/// asked. [sections]: the household's sections (plans/064); an older server
/// has none, so the app shows none. [expenseSplitEdit]: an expense's edit
/// may change its split, currency rate and base amount. [recipeContentEdit]:
/// a recipe's edit may replace its ingredients and steps. An older server
/// refuses those fields and the whole edit with them, so the editors offer
/// each change only when told. [recurringAnchorDay]: a new repeating expense
/// may say the day of the month it keeps to (anchor_day); an older server
/// refuses the field. [guestStart]: a signed-out device may make a guest
/// account without an invite (D-79), so a first launch opens straight into
/// the household's list; null when the server could not be asked, false on
/// an older server, which keeps the account-first welcome. [spokenInvites]:
/// an invite also answers a short spoken code (4 letters, 48 hours).
/// [householdSeniority]: a household has no admin (D-82): who moved in first
/// decides, members carry what the reader may do with them (remove, "Moved
/// out"), and a former member keeps their money. Without it the app keeps
/// the admin role's screens as they were. [memberMerge]: "That was me"
/// (D-83): someone who came back can say a lost guest was them, and a
/// housemate confirms; without it the app offers nothing of it.
typedef ServerFeatures = ({
  bool email,
  bool pinwallReminderEdit,
  bool memberStay,
  bool? mealPlanEntries,
  bool sections,
  bool expenseSplitEdit,
  bool recipeContentEdit,
  bool recurringAnchorDay,
  bool? guestStart,
  bool spokenInvites,
  bool householdSeniority,
  bool memberMerge,
});

/// Whether the server lets someone go on as themselves on another device with
/// a code (`/auth/handover`); an older one does not.
final handoverOfferedProvider = FutureProvider<bool>((ref) async {
  final data = await ref.watch(serverProvidersAnswerProvider.future);
  return data?['handover'] == true;
});

/// Whether the server keeps a cleaning plan (plans/076); an older one takes
/// none, so none is offered.
final cleaningPlanOfferedProvider = FutureProvider<bool>((ref) async {
  final data = await ref.watch(serverProvidersAnswerProvider.future);
  return data?['cleaning_plan'] == true;
});

final serverFeaturesProvider = FutureProvider<ServerFeatures>((ref) async {
  final data = await ref.watch(serverProvidersAnswerProvider.future);
  return (
    // Missing key (an older server) or no answer: as before, email shows.
    email: data?['email'] != false,
    // Missing key or no answer: the edit might be refused, so it waits.
    pinwallReminderEdit: data?['pinwall_reminder_edit'] == true,
    // Missing key or no answer: the route may not exist.
    memberStay: data?['member_stay'] == true,
    mealPlanEntries: data == null ? null : data['meal_plan_entries'] == true,
    sections: data?['sections'] == true,
    expenseSplitEdit: data?['expense_split_edit'] == true,
    recipeContentEdit: data?['recipe_content_edit'] == true,
    recurringAnchorDay: data?['recurring_anchor_day'] == true,
    guestStart: data == null ? null : data['guest_start'] == true,
    spokenInvites: data?['spoken_invites'] == true,
    householdSeniority: data?['household_seniority'] == true,
    memberMerge: data?['member_merge'] == true,
  );
});
