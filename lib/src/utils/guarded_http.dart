import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

typedef AddressLookup = Future<List<InternetAddress>> Function(String host);

/// Runs [body] so that every `package:http` request made inside it, such as
/// the DID document fetches of `ssi` and `didcomm`, goes through a
/// [GuardedHttpClient].
///
/// DIDs are chosen by callers, so resolving one makes this server fetch from
/// a host the caller picked. Wrap resolution in this to keep those fetches
/// away from internal addresses.
R runWithGuardedHttp<R>(
  R Function() body, {
  AddressLookup lookup = InternetAddress.lookup,
  bool Function(InternetAddress) isAllowed = isPublicAddress,
}) => http.runWithClient(
  body,
  () => GuardedHttpClient(lookup: lookup, isAllowed: isAllowed),
);

/// An HTTP client that only connects to public addresses.
///
/// Every connection, including each redirect, resolves its host and is
/// refused if any of the resolved addresses is not public. It then connects
/// to the vetted address, so a DNS answer that changes between check and
/// connect cannot redirect it. TLS still verifies the certificate against the
/// requested host name.
///
/// Requests follow at most [maxRedirects] redirects, and a response body
/// larger than [maxResponseBytes] fails the request.
class GuardedHttpClient extends http.BaseClient {
  GuardedHttpClient({
    AddressLookup lookup = InternetAddress.lookup,
    bool Function(InternetAddress) isAllowed = isPublicAddress,
    this.maxRedirects = defaultMaxRedirects,
    this.maxResponseBytes = defaultMaxResponseBytes,
    Duration connectionTimeout = defaultConnectionTimeout,
  }) : _lookup = lookup,
       _isAllowed = isAllowed {
    final client = HttpClient()
      ..connectionTimeout = connectionTimeout
      ..findProxy = ((_) => 'DIRECT')
      ..connectionFactory = _connect;
    _inner = IOClient(client);
  }

  static const defaultMaxRedirects = 3;
  static const defaultMaxResponseBytes = 2 * 1024 * 1024;
  static const defaultConnectionTimeout = Duration(seconds: 5);

  final int maxRedirects;
  final int maxResponseBytes;
  final AddressLookup _lookup;
  final bool Function(InternetAddress) _isAllowed;
  late final IOClient _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.maxRedirects > maxRedirects) {
      request.maxRedirects = maxRedirects;
    }
    final response = await _inner.send(request);

    final contentLength = response.contentLength;
    if (contentLength != null && contentLength > maxResponseBytes) {
      unawaited(response.stream.listen(null).cancel());
      throw http.ClientException('Response is too large', request.url);
    }

    return http.StreamedResponse(
      _limit(response.stream, request.url),
      response.statusCode,
      contentLength: contentLength,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void close() => _inner.close();

  Stream<List<int>> _limit(Stream<List<int>> stream, Uri url) async* {
    var received = 0;
    await for (final chunk in stream) {
      received += chunk.length;
      if (received > maxResponseBytes) {
        throw http.ClientException('Response is too large', url);
      }
      yield chunk;
    }
  }

  Future<ConnectionTask<Socket>> _connect(
    Uri uri,
    String? proxyHost,
    int? proxyPort,
  ) async {
    if (proxyHost != null) {
      throw const SocketException('Connections through a proxy are refused');
    }
    if (uri.scheme != 'https' && uri.scheme != 'http') {
      throw const SocketException('Only http and https are allowed');
    }

    final addresses = await _lookup(uri.host);
    if (addresses.isEmpty || !addresses.every(_isAllowed)) {
      // The host and address are not included: this message can reach the
      // caller that chose the DID.
      throw const SocketException('Refused to connect to a non-public address');
    }

    final task = await Socket.startConnect(addresses.first, uri.port);
    final socket = uri.scheme == 'https'
        ? task.socket.then((s) => SecureSocket.secure(s, host: uri.host))
        : task.socket;
    return ConnectionTask.fromSocket(socket, task.cancel);
  }
}

/// Whether [address] is a public unicast address: not loopback, private,
/// link-local (which includes cloud metadata endpoints), shared, multicast,
/// reserved or documentation space. IPv6 forms that embed an IPv4 address are
/// judged by that address.
bool isPublicAddress(InternetAddress address) {
  final bytes = address.rawAddress;
  if (address.type == InternetAddressType.IPv4) return _isPublicIPv4(bytes);
  if (address.type != InternetAddressType.IPv6 || bytes.length != 16) {
    return false;
  }

  bool zero(int from, int to) =>
      bytes.sublist(from, to).every((byte) => byte == 0);

  // ::ffff:a.b.c.d (IPv4-mapped)
  if (zero(0, 10) && bytes[10] == 0xff && bytes[11] == 0xff) {
    return _isPublicIPv4(bytes.sublist(12));
  }
  // ::/96: unspecified, loopback and deprecated IPv4-compatible addresses
  if (zero(0, 12)) return false;
  // 64:ff9b::/96 (NAT64)
  if (bytes[0] == 0x00 &&
      bytes[1] == 0x64 &&
      bytes[2] == 0xff &&
      bytes[3] == 0x9b &&
      zero(4, 12)) {
    return _isPublicIPv4(bytes.sublist(12));
  }
  // 64:ff9b:1::/48 (local-use NAT64)
  if (bytes[0] == 0x00 &&
      bytes[1] == 0x64 &&
      bytes[2] == 0xff &&
      bytes[3] == 0x9b &&
      bytes[4] == 0x00 &&
      bytes[5] == 0x01) {
    return false;
  }
  // 2002::/16 (6to4) embeds an IPv4 address in bytes 2-5
  if (bytes[0] == 0x20 && bytes[1] == 0x02) {
    return _isPublicIPv4(bytes.sublist(2, 6));
  }
  // 2001::/32 (Teredo) and 2001:db8::/32 (documentation)
  if (bytes[0] == 0x20 && bytes[1] == 0x01) {
    if (bytes[2] == 0x00 && bytes[3] == 0x00) return false;
    if (bytes[2] == 0x0d && bytes[3] == 0xb8) return false;
  }
  // 100::/64 (discard)
  if (bytes[0] == 0x01 && bytes[1] == 0x00 && zero(2, 8)) return false;
  // fc00::/7 (unique local, including fd00:ec2::254), fe80::/10 (link-local),
  // fec0::/10 (site-local), ff00::/8 (multicast)
  if ((bytes[0] & 0xfe) == 0xfc) return false;
  if (bytes[0] == 0xfe && (bytes[1] & 0x80) == 0x80) return false;
  if (bytes[0] == 0xff) return false;
  return true;
}

bool _isPublicIPv4(Uint8List bytes) {
  final a = bytes[0], b = bytes[1], c = bytes[2];
  if (a == 0) return false; // 0.0.0.0/8
  if (a == 10) return false; // 10.0.0.0/8
  if (a == 100 && b >= 64 && b <= 127) return false; // 100.64.0.0/10
  if (a == 127) return false; // 127.0.0.0/8
  if (a == 169 && b == 254) return false; // 169.254.0.0/16
  if (a == 172 && b >= 16 && b <= 31) return false; // 172.16.0.0/12
  if (a == 192 && b == 0 && c == 0) return false; // 192.0.0.0/24
  if (a == 192 && b == 0 && c == 2) return false; // 192.0.2.0/24
  if (a == 192 && b == 168) return false; // 192.168.0.0/16
  if (a == 198 && (b == 18 || b == 19)) return false; // 198.18.0.0/15
  if (a == 198 && b == 51 && c == 100) return false; // 198.51.100.0/24
  if (a == 203 && b == 0 && c == 113) return false; // 203.0.113.0/24
  if (a >= 224) return false; // multicast, reserved, broadcast
  return true;
}
