import 'dart:async';
import 'dart:io';

import 'package:ssi/ssi.dart';

import '../../utils/guarded_http.dart';

/// Resolves DIDs with every network fetch restricted to public addresses
/// (see [GuardedHttpClient]) and the whole resolution bounded by [timeout].
/// Connections still open when it times out are closed.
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

  static const defaultTimeout = defaultGuardedHttpTimeout;

  final Duration timeout;
  final DidResolver _resolver;
  final AddressLookup _lookup;
  final bool Function(InternetAddress) _isAllowed;

  @override
  Future<DidDocument> resolveDid(String did) async {
    try {
      return await runWithGuardedHttp(
        () => _resolver.resolveDid(did),
        timeout: timeout,
        lookup: _lookup,
        isAllowed: _isAllowed,
      );
    } on TimeoutException {
      throw SsiException(
        message: 'DID resolution timed out',
        code: SsiExceptionType.unableToResolveDid.code,
      );
    }
  }
}
