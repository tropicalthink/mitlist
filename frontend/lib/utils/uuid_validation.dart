import 'package:uuid/uuid.dart';

const _canonicalNamespacePrefix = 'mitlist:canonical:';

/// True when [id] is a UUID the backend will accept in JSON fields typed as
/// `uuid.UUID`. Bundled grocery seed uses stable slugs (e.g. `milk`) locally;
/// those must not be sent to the API until the server graph has assigned a UUID.
bool isApiUuid(String? id) =>
    id != null && id.isNotEmpty && Uuid.isValidUUID(fromString: id);

final Map<String, String> _apiIdsBySlug = {};

/// Deterministic API id for local grocery canonical slugs. Each slug's id is
/// derived once per process: a grocery delta maps the whole catalog.
String apiCanonicalId(String localId) => isApiUuid(localId)
    ? localId
    : _apiIdsBySlug.putIfAbsent(localId, () => _deriveApiId(localId));

String _deriveApiId(String slug) =>
    const Uuid().v5(Namespace.url.value, '$_canonicalNamespacePrefix$slug');
