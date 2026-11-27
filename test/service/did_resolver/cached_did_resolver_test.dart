import 'package:meeting_place_control_plane_api/src/service/did_resolver/cached_did_resolver.dart';
import 'package:ssi/ssi.dart';
import 'package:test/test.dart';

const _attackerDid = 'did:web:attacker.example';
const _victimDid = 'did:web:victim.example';

DidDocument _document(String id) => DidDocument.fromJson({
  '@context': ['https://www.w3.org/ns/did/v1'],
  'id': id,
});

/// Serves a fixed document per DID and counts lookups.
class _StubDidResolver implements DidResolver {
  _StubDidResolver(this._documents);

  final Map<String, DidDocument> _documents;
  final requested = <String>[];

  @override
  Future<DidDocument> resolveDid(String did) async {
    requested.add(did);
    return _documents[did]!;
  }
}

void main() {
  test('serves a repeated lookup from the cache', () async {
    final stub = _StubDidResolver({_victimDid: _document(_victimDid)});
    final resolver = CachedDidResolver(resolver: stub);

    await resolver.resolveDid(_victimDid);
    final second = await resolver.resolveDid(_victimDid);

    expect(second.id, _victimDid);
    expect(stub.requested, [_victimDid]);
  });

  test('rejects a document whose id is not the requested DID', () async {
    final resolver = CachedDidResolver(
      resolver: _StubDidResolver({_attackerDid: _document(_victimDid)}),
    );

    await expectLater(
      resolver.resolveDid(_attackerDid),
      throwsA(isA<SsiException>()),
    );
  });

  test('a mismatched document does not poison the claimed DID', () async {
    final stub = _StubDidResolver({
      _attackerDid: _document(_victimDid),
      _victimDid: _document(_victimDid),
    });
    final resolver = CachedDidResolver(resolver: stub);

    await expectLater(resolver.resolveDid(_attackerDid), throwsA(anything));
    await resolver.resolveDid(_victimDid);

    expect(stub.requested, [_attackerDid, _victimDid]);
  });

  test('instances do not share cached documents', () async {
    final stub = _StubDidResolver({_victimDid: _document(_victimDid)});

    await CachedDidResolver(resolver: stub).resolveDid(_victimDid);
    await CachedDidResolver(resolver: stub).resolveDid(_victimDid);

    expect(stub.requested, [_victimDid, _victimDid]);
  });
}
