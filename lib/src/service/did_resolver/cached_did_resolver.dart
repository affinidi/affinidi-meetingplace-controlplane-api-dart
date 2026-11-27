import 'package:ssi/ssi.dart';

import '../../utils/date_time.dart';

/// Caches resolved DID documents per resolver instance.
///
/// Entries are keyed by the DID that was requested, and a document whose `id`
/// differs from that DID is rejected. Otherwise a `did:web` host could return
/// a document claiming another DID and poison that DID's cache entry for every
/// later caller.
///
/// Entries expire after [ttl] so rotated keys of `did:web`/`did:webvh` DIDs are
/// picked up without a restart, and at most [maxEntries] are kept because
/// callers choose which DIDs get resolved.
class CachedDidResolver implements DidResolver {
  CachedDidResolver({
    String? resolverAddress,
    DidResolver? resolver,
    this.ttl = defaultTtl,
    this.maxEntries = defaultMaxEntries,
    DateTime Function() now = nowUtc,
  }) : _resolver =
           resolver ?? UniversalDIDResolver(resolverAddress: resolverAddress),
       _now = now;

  static const defaultTtl = Duration(minutes: 5);
  static const defaultMaxEntries = 1000;

  final Duration ttl;
  final int maxEntries;
  final DidResolver _resolver;
  final DateTime Function() _now;

  // Insertion-ordered, so the first key is always the oldest entry.
  final Map<String, ({DidDocument document, DateTime expiresAt})> _cache = {};

  @override
  Future<DidDocument> resolveDid(String did) async {
    final cached = _cache[did];
    if (cached != null && _now().isBefore(cached.expiresAt)) {
      return cached.document;
    }

    final didDocument = await _resolver.resolveDid(did);
    if (didDocument.id != did) {
      throw SsiException(
        message: 'Resolved DID document id does not match the requested DID',
        code: SsiExceptionType.invalidDidDocument.code,
      );
    }

    _cache.remove(did);
    if (_cache.isNotEmpty && _cache.length >= maxEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[did] = (document: didDocument, expiresAt: _now().add(ttl));
    return didDocument;
  }
}
