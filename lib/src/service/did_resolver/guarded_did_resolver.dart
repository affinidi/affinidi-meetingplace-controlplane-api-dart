import 'dart:async';
import 'dart:io';

import 'package:ssi/ssi.dart';

import '../../utils/guarded_http.dart';

/// Resolves DIDs with every network fetch restricted to public addresses
/// (see [GuardedHttpClient]) and the whole resolution bounded by [timeout].
///
/// Use it for DIDs that callers choose, such as `did:web` and `did:webvh`
/// DIDs, which make this server fetch from the host named in the DID.
class GuardedDidResolver implements DidResolver {
  GuardedDidResolver({
    DidResolver? resolver,
    this.timeout = defaultTimeout,
    AddressLookup lookup = InternetAddress.lookup,
    bool Function(InternetAddress) isAllowed = isPublicAddress,
  }) : _resolver = resolver ?? UniversalDIDResolver(),
       _lookup = lookup,
       _isAllowed = isAllowed;

  static const defaultTimeout = Duration(seconds: 15);

  final Duration timeout;
  final DidResolver _resolver;
  final AddressLookup _lookup;
  final bool Function(InternetAddress) _isAllowed;

  @override
  Future<DidDocument> resolveDid(String did) {
    return runWithGuardedHttp(
      () => _resolver.resolveDid(did),
      lookup: _lookup,
      isAllowed: _isAllowed,
    ).timeout(
      timeout,
      onTimeout: () => throw SsiException(
        message: 'DID resolution timed out',
        code: SsiExceptionType.unableToResolveDid.code,
      ),
    );
  }
}
