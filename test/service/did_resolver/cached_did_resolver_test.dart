import 'package:meeting_place_control_plane_api/src/core/logger/logger.dart';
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

class _RecordingLogger implements Logger {
  final warnings = <String>[];

  @override
  void warn(String message, {Object? error, StackTrace? stackTrace}) =>
      warnings.add(message);

  @override
  void debug(String message, {Object? error, StackTrace? stackTrace}) {}
  @override
  void info(String message, {Object? error, StackTrace? stackTrace}) {}
  @override
  void error(String message, {Object? error, StackTrace? stackTrace}) {}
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

  test(
    'logs both DIDs on a mismatch but keeps them out of the error',
    () async {
      final logger = _RecordingLogger();
      final resolver = CachedDidResolver(
        resolver: _StubDidResolver({_attackerDid: _document(_victimDid)}),
        logger: logger,
      );

      final error = await resolver
          .resolveDid(_attackerDid)
          .then<Object?>((_) => null, onError: (Object e) => e);

      expect(error, isA<SsiException>());
      expect(error.toString(), isNot(contains(_attackerDid)));
      expect(error.toString(), isNot(contains(_victimDid)));
      expect(logger.warnings, hasLength(1));
      expect(logger.warnings.single, contains('requested $_attackerDid'));
      expect(logger.warnings.single, contains('document id $_victimDid'));
    },
  );

  test('sanitises and shortens a mismatched document id in the log', () async {
    final forgedId = 'did:web:x\nFAKE LOG LINE${'a' * 200}';
    final logger = _RecordingLogger();
    final resolver = CachedDidResolver(
      resolver: _StubDidResolver({_attackerDid: _document(forgedId)}),
      logger: logger,
    );

    await expectLater(resolver.resolveDid(_attackerDid), throwsA(anything));

    final warning = logger.warnings.single;
    expect(warning, isNot(contains('\n')));
    expect(warning, contains('did:web:x?FAKE?LOG?LINE'));
    expect(warning, endsWith('…'));
    expect(warning.length, lessThan(forgedId.length));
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

  test('re-resolves a DID once its entry has expired', () async {
    final stub = _StubDidResolver({_victimDid: _document(_victimDid)});
    var now = DateTime.utc(2026);
    final resolver = CachedDidResolver(
      resolver: stub,
      ttl: const Duration(minutes: 5),
      now: () => now,
    );

    await resolver.resolveDid(_victimDid);
    now = now.add(const Duration(minutes: 4, seconds: 59));
    await resolver.resolveDid(_victimDid);
    expect(stub.requested, [_victimDid]);

    now = now.add(const Duration(seconds: 1));
    await resolver.resolveDid(_victimDid);
    expect(stub.requested, [_victimDid, _victimDid]);
  });

  test('evicts the oldest entry once maxEntries is reached', () async {
    const thirdDid = 'did:web:third.example';
    final stub = _StubDidResolver({
      _attackerDid: _document(_attackerDid),
      _victimDid: _document(_victimDid),
      thirdDid: _document(thirdDid),
    });
    final resolver = CachedDidResolver(resolver: stub, maxEntries: 2);

    await resolver.resolveDid(_attackerDid);
    await resolver.resolveDid(_victimDid);
    await resolver.resolveDid(thirdDid);
    stub.requested.clear();

    await resolver.resolveDid(_victimDid);
    await resolver.resolveDid(thirdDid);
    expect(stub.requested, isEmpty);

    await resolver.resolveDid(_attackerDid);
    expect(stub.requested, [_attackerDid]);
  });

  test('instances do not share cached documents', () async {
    final stub = _StubDidResolver({_victimDid: _document(_victimDid)});

    await CachedDidResolver(resolver: stub).resolveDid(_victimDid);
    await CachedDidResolver(resolver: stub).resolveDid(_victimDid);

    expect(stub.requested, [_victimDid, _victimDid]);
  });
}
