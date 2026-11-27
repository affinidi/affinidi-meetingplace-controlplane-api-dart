import 'package:ssi/ssi.dart';

/// Caches resolved DID documents per resolver instance.
///
/// Entries are keyed by the DID that was requested, and a document whose `id`
/// differs from that DID is rejected. Otherwise a `did:web` host could return
/// a document claiming another DID and poison that DID's cache entry for every
/// later caller.
class CachedDidResolver implements DidResolver {
  CachedDidResolver({String? resolverAddress, DidResolver? resolver})
    : _resolver =
          resolver ?? UniversalDIDResolver(resolverAddress: resolverAddress);

  final DidResolver _resolver;
  final Map<String, DidDocument> _cache = {};

  @override
  Future<DidDocument> resolveDid(String did) async {
    final cached = _cache[did];
    if (cached != null) return cached;

    final didDocument = await _resolver.resolveDid(did);
    if (didDocument.id != did) {
      throw SsiException(
        message: 'Resolved DID document id does not match the requested DID',
        code: SsiExceptionType.invalidDidDocument.code,
      );
    }

    _cache[did] = didDocument;
    return didDocument;
  }
}
