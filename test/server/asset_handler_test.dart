import 'dart:io';

import 'package:meeting_place_control_plane_api/src/server/asset_handler.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late String staticDirectory;
  late Router router;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('asset_handler_test');
    staticDirectory = '${root.path}/static';
    await Directory('$staticDirectory/nested').create(recursive: true);
    await File('$staticDirectory/banner.svg').writeAsString('<svg/>');
    await File('$staticDirectory/banner.png').writeAsBytes([1, 2, 3]);
    await File('$staticDirectory/index.html').writeAsString('<html/>');
    await File('$staticDirectory/nested/inner.svg').writeAsString('<svg/>');
    await File('${root.path}/secret.svg').writeAsString('secret');
    await Link('$staticDirectory/link.svg').create('${root.path}/secret.svg');

    router = Router()
      ..get(
        '/asset/<imageName>',
        (Request req, String imageName) =>
            serveAsset(imageName, staticDirectory: staticDirectory),
      );
  });

  tearDown(() => root.delete(recursive: true));

  Future<Response> get(String path) =>
      router.call(Request('GET', Uri.parse('http://localhost$path')));

  test('serves an svg with its content type', () async {
    final response = await get('/asset/banner.svg');

    expect(response.statusCode, 200);
    expect(response.headers['content-type'], 'image/svg+xml');
    expect(await response.readAsString(), '<svg/>');
  });

  test('serves a png with its content type', () async {
    final response = await get('/asset/banner.png');

    expect(response.statusCode, 200);
    expect(response.headers['content-type'], 'image/png');
  });

  test('returns 404 for a missing image', () async {
    expect((await get('/asset/missing.svg')).statusCode, 404);
  });

  test('returns 404 for a file that is not an image', () async {
    expect((await get('/asset/index.html')).statusCode, 404);
  });

  for (final path in [
    '/asset/..%2Fsecret.svg',
    '/asset/..%252Fsecret.svg',
    '/asset/%2E%2E%2Fsecret.svg',
    '/asset/..%5Csecret.svg',
    '/asset/nested%2Finner.svg',
    '/asset/..',
    '/asset/.hidden.svg',
  ]) {
    test('does not serve $path', () async {
      final response = await get(path);

      expect(response.statusCode, 404);
      expect(await response.readAsString(), isNot('secret'));
    });
  }

  test('does not follow a symbolic link out of the directory', () async {
    expect((await get('/asset/link.svg')).statusCode, 404);
  });

  test('rejects names with separators when called directly', () async {
    for (final name in ['../secret.svg', 'nested/inner.svg', r'..\x.svg']) {
      final response = await serveAsset(name, staticDirectory: staticDirectory);
      expect(response.statusCode, 404, reason: name);
    }
  });
}
