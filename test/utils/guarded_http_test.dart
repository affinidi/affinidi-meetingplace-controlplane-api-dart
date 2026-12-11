import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:meeting_place_control_plane_api/src/service/did_resolver/did_resolver.dart';
import 'package:meeting_place_control_plane_api/src/utils/guarded_http.dart';
import 'package:ssi/ssi.dart';
import 'package:test/test.dart';

void main() {
  group('isPublicAddress', () {
    for (final address in [
      '0.0.0.0',
      '10.1.2.3',
      '100.64.0.1',
      '127.0.0.1',
      '169.254.169.254',
      '172.16.0.1',
      '172.31.255.255',
      '192.0.0.1',
      '192.0.2.1',
      '192.168.1.1',
      '198.18.0.1',
      '198.51.100.1',
      '203.0.113.1',
      '224.0.0.1',
      '255.255.255.255',
      '::',
      '::1',
      '::127.0.0.1',
      '::ffff:127.0.0.1',
      '::ffff:169.254.169.254',
      '::ffff:0:127.0.0.1',
      '::ffff:0:8.8.8.8',
      '64:ff9b::a00:1',
      '64:ff9b:1::1',
      '2002:a00:1::1',
      '2001::1',
      '2001:db8::1',
      '100::1',
      'fc00::1',
      'fd00:ec2::254',
      'fe80::1',
      'fec0::1',
      'ff02::1',
    ]) {
      test('rejects $address', () {
        expect(isPublicAddress(InternetAddress(address)), isFalse);
      });
    }

    for (final address in [
      '1.1.1.1',
      '8.8.8.8',
      '172.15.0.1',
      '172.32.0.1',
      '100.63.0.1',
      '100.128.0.1',
      '::ffff:8.8.8.8',
      '64:ff9b::808:808',
      '2002:808:808::1',
      '2606:4700:4700::1111',
    ]) {
      test('accepts $address', () {
        expect(isPublicAddress(InternetAddress(address)), isTrue);
      });
    }
  });

  group('GuardedHttpClient', () {
    late HttpServer server;
    late List<String> requestedPaths;
    late List<String> lookedUp;

    // Loopback stands in for a public address; 127.0.0.2 for an internal one.
    final allowed = InternetAddress('127.0.0.1');
    final blocked = InternetAddress('127.0.0.2');
    // Nothing listens on ::1 at the test server's port.
    final unreachable = InternetAddress.loopbackIPv6;
    final dns = {
      'public.test': [allowed],
      'internal.test': [blocked],
      'mixed.test': [allowed, blocked],
      'fallback.test': [unreachable, allowed],
    };

    Future<List<InternetAddress>> lookup(String host) async {
      lookedUp.add(host);
      return dns[host] ?? [];
    }

    bool isAllowed(InternetAddress address) =>
        address == allowed || address == unreachable;

    // The test server speaks plain http.
    GuardedHttpClient client({
      int maxResponseBytes = 1024,
      Duration requestTimeout = GuardedHttpClient.defaultRequestTimeout,
    }) => GuardedHttpClient(
      lookup: lookup,
      isAllowed: isAllowed,
      allowPlainHttp: true,
      maxResponseBytes: maxResponseBytes,
      requestTimeout: requestTimeout,
    );

    Uri url(String host, String path) =>
        Uri.parse('http://$host:${server.port}$path');

    setUp(() async {
      requestedPaths = [];
      lookedUp = [];
      server = await HttpServer.bind(allowed, 0);
      server.listen((request) async {
        requestedPaths.add(request.uri.path);
        final response = request.response;
        switch (request.uri.path) {
          case '/ok':
            response.write('host=${request.headers.host}');
          case '/to-internal':
            await response.redirect(url('internal.test', '/ok'));
            return;
          case final p when p.startsWith('/loop/'):
            final n = int.parse(p.substring(6));
            await response.redirect(url('public.test', '/loop/${n + 1}'));
            return;
          case '/large-chunked':
            for (var i = 0; i < 4; i++) {
              response.write('x' * 512);
              await response.flush();
            }
          case '/large-declared':
            response.contentLength = 4096;
            response.write('x' * 4096);
        }
        await response.close();
      });
    });

    tearDown(() => server.close(force: true));

    test('fetches from an allowed host, sending its host name', () async {
      final response = await client().get(url('public.test', '/ok'));

      expect(response.statusCode, 200);
      expect(response.body, 'host=public.test');
    });

    test('refuses a host that resolves to a blocked address', () async {
      await expectLater(
        client().get(url('internal.test', '/ok')),
        throwsA(isA<http.ClientException>()),
      );
      expect(requestedPaths, isEmpty);
    });

    test('refuses a host with any blocked address among its answers', () async {
      await expectLater(
        client().get(url('mixed.test', '/ok')),
        throwsA(isA<http.ClientException>()),
      );
      expect(requestedPaths, isEmpty);
    });

    test('refuses a redirect to a blocked address', () async {
      await expectLater(
        client().get(url('public.test', '/to-internal')),
        throwsA(isA<http.ClientException>()),
      );
      expect(lookedUp, contains('internal.test'));
      expect(requestedPaths, ['/to-internal']);
    });

    test(
      'follows at most ${GuardedHttpClient.defaultMaxRedirects} redirects',
      () async {
        await expectLater(
          client().get(url('public.test', '/loop/0')),
          throwsA(isA<http.ClientException>()),
        );
        expect(
          requestedPaths,
          hasLength(GuardedHttpClient.defaultMaxRedirects + 1),
        );
      },
    );

    test('rejects a body larger than the limit', () async {
      await expectLater(
        client().get(url('public.test', '/large-chunked')),
        throwsA(isA<http.ClientException>()),
      );
    });

    test('rejects a declared length larger than the limit', () async {
      await expectLater(
        client().get(url('public.test', '/large-declared')),
        throwsA(isA<http.ClientException>()),
      );
    });

    test('refuses plain http unless allowed', () async {
      await expectLater(
        GuardedHttpClient(
          lookup: lookup,
          isAllowed: isAllowed,
        ).get(url('public.test', '/ok')),
        throwsA(isA<http.ClientException>()),
      );
      expect(lookedUp, isEmpty);
      expect(requestedPaths, isEmpty);
    });

    test('tries the next vetted address when one is unreachable', () async {
      final response = await client().get(url('fallback.test', '/ok'));

      expect(response.statusCode, 200);
      expect(requestedPaths, ['/ok']);
    });

    /// Starts a server on the allowed address that sends a chunked body one
    /// byte at a time for as long as the client stays connected. Returns its
    /// URL and a future that completes when the client closes the connection.
    Future<(Uri, Future<void>)> slowServer() async {
      final slow = await ServerSocket.bind(allowed, 0);
      addTearDown(slow.close);
      final closed = Completer<void>();
      slow.listen((socket) async {
        var open = true;
        socket.listen(
          (_) {},
          onDone: () {
            open = false;
            closed.complete();
          },
          onError: (_) {},
        );
        socket.write('HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n');
        while (open) {
          socket.write('1\r\nx\r\n');
          try {
            await socket.flush();
          } catch (_) {
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        socket.destroy();
      });
      return (Uri.parse('http://public.test:${slow.port}/'), closed.future);
    }

    test(
      'closes a response that is still being sent at the deadline',
      () async {
        final (slowUrl, closed) = await slowServer();

        await expectLater(
          client(
            maxResponseBytes: 1 << 20,
            requestTimeout: const Duration(milliseconds: 300),
          ).get(slowUrl),
          throwsA(
            isA<http.ClientException>().having(
              (e) => e.message,
              'message',
              'Request timed out',
            ),
          ),
        );
        await closed.timeout(const Duration(seconds: 5));
      },
    );

    test('runWithGuardedHttp closes connections when it times out', () async {
      final (slowUrl, closed) = await slowServer();

      await expectLater(
        runWithGuardedHttp(
          () => http.get(slowUrl),
          timeout: const Duration(milliseconds: 300),
          lookup: lookup,
          isAllowed: isAllowed,
          allowPlainHttp: true,
        ),
        throwsA(isA<TimeoutException>()),
      );
      await closed.timeout(const Duration(seconds: 5));
    });

    test('runWithGuardedHttp guards package:http calls in its zone', () async {
      final direct = Uri.parse('http://127.0.0.1:${server.port}/ok');

      await expectLater(
        runWithGuardedHttp(() => http.get(direct), allowPlainHttp: true),
        throwsA(isA<http.ClientException>()),
      );
      expect(requestedPaths, isEmpty);

      expect((await http.get(direct)).statusCode, 200);
    });
  });

  group('GuardedDidResolver', () {
    late ServerSocket server;
    late int connections;

    setUp(() async {
      connections = 0;
      server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((socket) {
        connections++;
        socket.destroy();
      });
    });

    tearDown(() => server.close());

    List<String> internalDids() => [
      'did:web:127.0.0.1%3A${server.port}',
      'did:web:localhost%3A${server.port}',
    ];

    test('control: without the guard, resolution connects', () async {
      for (final did in internalDids()) {
        await expectLater(
          UniversalDIDResolver().resolveDid(did),
          throwsA(anything),
        );
      }
      expect(connections, internalDids().length);
    });

    test('does not connect to an internal host', () async {
      for (final did in internalDids()) {
        await expectLater(
          GuardedDidResolver().resolveDid(did),
          throwsA(anything),
          reason: did,
        );
      }
      expect(connections, 0);
    });

    test('guards did:webvh log downloads', () async {
      final lookedUp = <String>[];
      final resolver = GuardedDidResolver(
        lookup: (host) async {
          lookedUp.add(host);
          return [InternetAddress.loopbackIPv4];
        },
      );

      await expectLater(
        resolver.resolveDid('did:webvh:QmSCID:internal.example'),
        throwsA(anything),
      );
      expect(lookedUp, ['internal.example']);
      expect(connections, 0);
    });

    test('times out a slow resolution', () async {
      final resolver = GuardedDidResolver(
        resolver: _NeverResolves(),
        timeout: const Duration(milliseconds: 50),
      );

      await expectLater(
        resolver.resolveDid('did:web:example.com'),
        throwsA(isA<SsiException>()),
      );
    });
  });
}

class _NeverResolves implements DidResolver {
  @override
  Future<DidDocument> resolveDid(String did) => Completer<DidDocument>().future;
}
