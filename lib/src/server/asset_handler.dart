import 'dart:io';

import 'package:shelf/shelf.dart';

const _contentTypes = {'.svg': 'image/svg+xml', '.png': 'image/png'};

// A plain file name: no path separators, no leading dot (so no `..`), and no
// percent sign, so an encoded separator can't be decoded later.
final _fileNamePattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');

/// Serves the image [imageName] from [staticDirectory].
///
/// Only image files directly inside [staticDirectory] are served; any other
/// name gets 404, so the route can't be used to read other files.
Future<Response> serveAsset(
  String imageName, {
  String staticDirectory = 'static',
}) async {
  final contentType = _contentTypeFor(imageName);
  if (contentType == null || !_fileNamePattern.hasMatch(imageName)) {
    return _notFound();
  }

  final file = File('$staticDirectory/$imageName');
  if (await FileSystemEntity.type(file.path, followLinks: false) !=
      FileSystemEntityType.file) {
    return _notFound();
  }

  return Response.ok(
    await file.readAsBytes(),
    headers: {HttpHeaders.contentTypeHeader: contentType},
  );
}

String? _contentTypeFor(String imageName) {
  final dot = imageName.lastIndexOf('.');
  if (dot < 0) return null;
  return _contentTypes[imageName.substring(dot).toLowerCase()];
}

Response _notFound() => Response.notFound('Image not found');
