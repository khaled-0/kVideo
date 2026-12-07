import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kvideo/kvideo.dart';

String dashManifest({required bool widevine}) =>
    '''<MPD xmlns="urn:mpeg:dash:schema:mpd:2011" xmlns:cenc="urn:mpeg:cenc:2013"
            type="static" mediaPresentationDuration="PT10S" minBufferTime="PT1S">
          <Period><AdaptationSet contentType="video" mimeType="video/mp4" codecs="avc1.42c01e">
          ${widevine ? '''<ContentProtection schemeIdUri="urn:mpeg:dash:mp4protection:2011"
            value="cenc" cenc:default_KID="30303030-3030-3030-3030-303030303035"/>
          <ContentProtection schemeIdUri="urn:uuid:edef8ba9-79d6-4ace-a3c8-27dcd51d21ed">
            <cenc:pssh>AAAARHBzc2gAAAAA7e+LqXnWSs6jyCfc1R0h7QAAACQIARIBNRoNd2lkZXZpbmVfdGVzdCIKMjAxNV90ZWFycyoCU0Q=</cenc:pssh>
          </ContentProtection>''' : ''}
          <Representation id="1" bandwidth="772315" width="320" height="142">
            <SegmentTemplate timescale="1" duration="10" initialization="init.mp4" media="seg-\$Number\$.m4s"/>
          </Representation></AdaptationSet></Period></MPD>''';

class DownloadEvents implements DownloadEventListener {
  final error = Completer<String>();
  final removed = Completer<String>();

  @override
  void onError(String id, String message) {
    if (!error.isCompleted) error.complete(message);
  }

  @override
  void onRemoved(String id) {
    if (!removed.isCompleted) removed.complete(id);
  }

  @override
  void onCompletion(String id, String location) {}

  @override
  void onProgress(String id, int progress) {}
}

// Holds a TCP connection open without ever starting the HTTP response.
class StalledServer {
  StalledServer(this.server) {
    server.listen((socket) {
      sockets.add(socket);
      socket.listen(
        (data) {
          if (!requested.isCompleted) {
            requested.complete(
              ascii.decode(data, allowInvalid: true).split('\r\n').first,
            );
          }
        },
        onDone: () {
          if (!disconnected.isCompleted) disconnected.complete();
        },
        onError: (Object error) {
          if (!disconnected.isCompleted) disconnected.complete();
        },
      );
    });
  }

  final ServerSocket server;
  final sockets = <Socket>[];
  final requested = Completer<String>();
  final disconnected = Completer<void>();

  String url(String path) => 'http://127.0.0.1:${server.port}/$path';

  Future<void> close() async {
    for (final socket in sockets) {
      socket.destroy();
    }
    await server.close();
  }
}

Future<HttpServer> serveManifest({required bool widevine}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final manifest = utf8.encode(dashManifest(widevine: widevine));
  server.listen((request) async {
    request.response.contentLength = manifest.length;
    request.response.add(manifest);
    await request.response.close();
  });
  return server;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final api = DownloadManagerApi();

  testWidgets('preparation failure stays visible in the download API', (
    _,
  ) async {
    final server = await serveManifest(widevine: false);
    final events = DownloadEvents();
    DownloadEventListener.setUp(events);
    const id = 'prep-test-failure';
    addTearDown(() async {
      await api.remove(id);
      DownloadEventListener.setUp(null);
      await server.close(force: true);
    });
    final url = 'http://127.0.0.1:${server.port}/test.mpd';
    expect(
      await api.download(Media(url: url, drmLicenseUrl: '$url/license'), id),
      id,
    );
    final error = await events.error.future.timeout(
      const Duration(seconds: 10),
    );
    expect(error, contains('No Widevine DRM init data'));
    final status = await api.getStatusFor(id);
    expect(status?.status, DownloadStatus.error);
    expect(status?.error, error);
    expect(status?.originUri, url);
    expect(await api.getAllDownloads(), contains(id));
    await api.remove(id);
    expect(await events.removed.future.timeout(const Duration(seconds: 3)), id);
    expect(await api.getStatusFor(id), isNull);
  });

  for (final phase in ['manifest', 'license']) {
    testWidgets('remove cancels a stalled $phase HTTP request', (_) async {
      final stalled = StalledServer(
        await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
      );
      final manifest = phase == 'license'
          ? await serveManifest(widevine: true)
          : null;
      final events = DownloadEvents();
      DownloadEventListener.setUp(events);
      final id = 'prep-test-cancel-$phase';
      addTearDown(() async {
        await api.remove(id);
        DownloadEventListener.setUp(null);
        await stalled.close();
        await manifest?.close(force: true);
      });
      final url = manifest == null
          ? stalled.url('test.mpd')
          : 'http://127.0.0.1:${manifest.port}/test.mpd';
      expect(
        await api.download(
          Media(url: url, drmLicenseUrl: stalled.url('license')),
          id,
        ),
        id,
      );
      final request = await stalled.requested.future.timeout(
        const Duration(seconds: 15),
      );
      expect(
        request,
        startsWith(phase == 'license' ? 'POST /license' : 'GET /test.mpd'),
      );
      await api.remove(id);
      expect(
        await events.removed.future.timeout(const Duration(seconds: 3)),
        id,
      );
      await stalled.disconnected.future.timeout(const Duration(seconds: 3));
      expect(await api.getStatusFor(id), isNull);
      expect(await api.getAllDownloads(), isNot(contains(id)));
      expect(events.error.isCompleted, isFalse);
    });
  }
}
