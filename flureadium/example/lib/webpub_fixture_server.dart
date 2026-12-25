import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';

import 'byte_range.dart';

/// Serves the bundled WebPub under `assets/webpub/` over a loopback HTTP
/// server, so "Open WebPub" exercises the remote-manifest open path with no
/// route to the internet. Integration tests must never depend on a public
/// host: a slow or unreachable one fails them for reasons that have nothing to
/// do with the plugin.
///
/// Web builds do not use this: there the fixture is fetched from the app's own
/// origin, which is just as local.
class WebPubFixtureServer {
  WebPubFixtureServer._(this._server) {
    _server.listen(_handle);
  }

  final HttpServer _server;

  /// URL of the fixture's manifest. Its relative hrefs resolve against it.
  String get manifestUrl => 'http://127.0.0.1:${_server.port}/manifest.json';

  static Future<WebPubFixtureServer> start() async => WebPubFixtureServer._(
    await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
  );

  Future<void> _handle(HttpRequest request) async {
    final name = request.uri.pathSegments.join('/');
    final response = request.response;
    try {
      final data = await rootBundle.load('assets/webpub/$name');
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      final isManifest = name == 'manifest.json';
      // Readium resolves the reading order against the self link and requires
      // it to be absolute, which only this server can know: the port is picked
      // at bind time.
      final body = isManifest
          ? utf8.encode(_withAbsoluteSelf(utf8.decode(bytes)))
          : bytes;
      response.headers.contentType = isManifest
          ? ContentType.json
          : ContentType.html;
      response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      final range = parseByteRange(
        request.headers.value(HttpHeaders.rangeHeader),
        body.length,
      );
      if (range != null) {
        response.statusCode = HttpStatus.partialContent;
        response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes ${range.start}-${range.end}/${body.length}',
        );
      }
      final slice = range == null
          ? body
          : body.sublist(range.start, range.end + 1);
      // Readium identifies a manifest by reading it whole, which it does only
      // when the length is known; a chunked response stays "some JSON".
      response.contentLength = slice.length;
      response.add(slice);
    } on FlutterError {
      // rootBundle reports a missing asset as a FlutterError.
      response.statusCode = HttpStatus.notFound;
    }
    await response.close();
  }

  String _withAbsoluteSelf(String manifest) {
    final json = jsonDecode(manifest) as Map<String, dynamic>;
    for (final link in json['links'] as List<dynamic>) {
      final map = link as Map<String, dynamic>;
      if (map['rel'] == 'self') map['href'] = manifestUrl;
    }
    return jsonEncode(json);
  }

  Future<void> close() => _server.close(force: true);
}
