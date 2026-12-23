// A link that says which mitlist server it is for. Someone's own server is
// not where the store app looks by itself, so an invite or a QR code from one
// carries the server's address, and the app asks before it goes there
// (screens/auth/connect_screen.dart).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../providers/auth_provider.dart';
import '../providers/oauth_provider.dart';
import '../services/api_client.dart';
import 'invite_link.dart';

/// A server and, when the link was an invite, its code.
class ServerLink {
  const ServerLink({required this.server, this.invite});

  /// The server's address (`https://lists.example.org`), or null for the one
  /// this app was built for.
  final String? server;
  final String? invite;

  /// What to call the server: its name, with a port when it has one.
  String get host => hostOf(server ?? inviteLinkBase(isWeb: false));

  /// The page that asks whether to go there.
  String get path => Uri(path: '/connect', queryParameters: {
        'server': server ?? inviteLinkBase(isWeb: false),
        if (invite != null) 'invite': invite!,
      }).toString();

  static String hostOf(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return url;
    return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
  }
}

/// [text] as a server's address: "lists.example.org", "https://…/", a whole
/// link copied from the browser. Null when it is none. Without a scheme it is
/// https, which the phone app needs.
String? serverAddress(String text) {
  var t = text.trim();
  if (t.isEmpty || t.contains(RegExp(r'\s'))) return null;
  if (!t.contains('://')) t = 'https://$t';
  final uri = Uri.tryParse(t);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'https' && uri.scheme != 'http') return null;
  if (!uri.host.contains('.') &&
      !uri.host.contains(':') &&
      uri.host != 'localhost') {
    return null;
  }
  return uri.origin;
}

final _urlInText = RegExp(r'(?:https?|mitlist)://[^\s<>"]+');
final _invitePattern = RegExp(r'^[A-Za-z0-9\-]{4,}$');

/// The server a scanned, pasted or opened [text] is for: an invite link
/// (`https://lists.example.org/join/CODE`), a server's own QR code
/// (`…/connect`), or the app form of either with `server=`. A message around
/// the link is fine. Null for anything else, a bare code included: that one
/// is for the server the app already uses.
ServerLink? readServerLink(String text) {
  final match = _urlInText.firstMatch(text)?.group(0);
  final uri = match == null ? null : Uri.tryParse(match);
  return uri == null ? null : serverLinkOf(uri);
}

/// [readServerLink] for a link that is already a [Uri], the path the router
/// was given included.
ServerLink? serverLinkOf(Uri uri) {
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segments.isEmpty) return null;
  final isJoin = segments.length >= 2 && segments[0] == 'join';
  final isConnect = segments.length == 1 && segments[0] == 'connect';
  if (!isJoin && !isConnect) return null;

  final web = uri.scheme == 'https' || uri.scheme == 'http';
  final address =
      web ? uri.origin : serverAddress(uri.queryParameters['server'] ?? '');
  if (address == null) return null;
  final code = isJoin ? segments[1] : uri.queryParameters['invite'];
  return ServerLink(
    // The hosted app's links are for the server this app was built for.
    server: _isHosted(address) ? null : address,
    invite: code != null && _invitePattern.hasMatch(code)
        ? code.toUpperCase()
        : null,
  );
}

bool _isHosted(String address) {
  final host = Uri.parse(address).host;
  return address == inviteLinkBase(isWeb: false) ||
      host == 'mitlist.me' ||
      host.endsWith('.mitlist.me');
}

/// The server a pasted or scanned [text] is for when the app uses another
/// one now, so its page (`ServerLink.path`) can ask about it. A browser stays
/// on the server that sent the page.
ServerLink? linkToAnotherServer(ProviderContainer container, String text) {
  if (ApiConfig.isWeb) return null;
  final link = readServerLink(text);
  if (link == null) return null;
  final answer = container.read(serverProvidersAnswerProvider).valueOrNull;
  return isCurrentServer(link, webAppUrl: webAppUrlOf(answer)) ? null : link;
}

/// Where a server says its web app is, in its answer to `/oauth/providers`.
String? webAppUrlOf(Map<String, dynamic>? answer) {
  final url = answer?['web_app_url'];
  return url is String ? url : null;
}

/// Whether [link] is for the server the app talks to now. [webAppUrl] is
/// where that server says its web app is (`web_app_url`), which differs from
/// the API's address on some servers.
bool isCurrentServer(ServerLink link, {String? webAppUrl}) {
  final target = link.server;
  if (target == null) return ApiConfig.runtimeBaseUrl == null;
  final now = serverAddress(ApiConfig.baseUrl);
  if (target == now) return true;
  return webAppUrl != null && serverAddress(webAppUrl) == target;
}

/// The path that opens [path] (`/join/CODE`, `/connect`) in the phone app: a
/// server someone runs themselves adds its address, since the app would look
/// on the hosted service otherwise.
String inAppPath(String path) => ApiConfig.servedByItsOwnServer
    ? '$path?server=${Uri.encodeQueryComponent(ApiConfig.baseUrl)}'
    : path;

/// Points the app at [url] (null: the server it was built for). Whoever is
/// signed in is signed out of the old one on this device first.
Future<void> switchServer(ProviderContainer container, String? url) async {
  final auth = await container.read(authServiceProviderAsync.future);
  await auth.clearLocalSession();
  container.read(authStateProvider.notifier).state = false;
  container.read(isGuestProvider.notifier).state = false;
  final prefs = await SharedPreferences.getInstance();
  if (url == null) {
    await prefs.remove(ApiConfig.serverUrlKey);
  } else {
    await prefs.setString(ApiConfig.serverUrlKey, url);
  }
  ApiConfig.setRuntimeBaseUrl(url);
  // A new address needs a new Dio; the auth service keeps one, and what the
  // server offers follows dioProvider by itself.
  container.invalidate(dioProvider);
  container.invalidate(authServiceProviderAsync);
}

/// Where the router goes instead of [uri], or null to go on as asked. A link
/// into the app that names another server opens the page that asks about it;
/// one that names the server in use is an ordinary invite. On a self-hosted
/// server's web app `/connect` is the page with the code for the phone.
String? connectRedirect(
  Uri uri, {
  required bool isWeb,
  String? Function()? webAppUrl,
}) {
  final connect = uri.path == '/connect';
  if (isWeb) {
    return connect && !ApiConfig.servedByItsOwnServer ? '/home' : null;
  }
  if (!connect && !uri.queryParameters.containsKey('server')) return null;
  final link = serverLinkOf(uri);
  if (link == null) return connect ? '/home' : null;
  if (isCurrentServer(link, webAppUrl: webAppUrl?.call())) {
    if (!connect) return null;
    return link.invite == null ? '/home' : '/join/${link.invite}';
  }
  return connect ? null : link.path;
}
