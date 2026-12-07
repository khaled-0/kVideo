import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:kvideo/kvideo.dart';

import 'demo_sources.dart';
import 'downloads_demo.dart';
import 'playback_demo.dart';
import 'quick_start.dart';

void main() => runApp(const ExampleApp());

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'kVideo Lab',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: const Color(0xff168065)),
    darkTheme: ThemeData(
      colorSchemeSeed: const Color(0xff168065),
      brightness: Brightness.dark,
    ),
    home: const _Catalog(),
  );
}

class _Catalog extends StatefulWidget {
  const _Catalog();

  @override
  State<_Catalog> createState() => _CatalogState();
}

class _CatalogState extends State<_Catalog> {
  final _android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  final _ios = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  late final OfflineLibrary? _library;

  @override
  void initState() {
    super.initState();
    _library = _android || _ios ? OfflineLibrary() : null;
  }

  @override
  void dispose() {
    _library?.dispose();
    super.dispose();
  }

  void _open(Widget page) =>
      Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final supported = _android || _ios;

    Widget tile(
      String title,
      String description,
      IconData icon,
      Widget page, {
      bool androidOnly = false,
    }) {
      final enabled = supported && (!androidOnly || _android);
      return Card(
        child: ListTile(
          enabled: enabled,
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(
            androidOnly ? '$description · Android only' : description,
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: enabled ? () => _open(page) : null,
        ),
      );
    }

    Widget section(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
      child: Text(title, style: theme.textTheme.titleMedium),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('kVideo Lab')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                Card(
                  color: theme.colorScheme.primaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'DEMO CATALOG',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'One plugin. Real playback flows.',
                          style: theme.textTheme.headlineSmall?.copyWith(
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          supported
                              ? 'Pick a scenario and start playback. The example owns the controls; kVideo owns the native player.'
                              : 'Run on Android or iOS to try native playback.',
                          style: TextStyle(
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                section('Playback'),
                tile(
                  'Quick start',
                  'Play a remote MP4 with minimal controls',
                  Icons.play_circle_outline,
                  const QuickStart(),
                ),
                tile(
                  'Player controls',
                  'Timeline, speed, fit and fullscreen',
                  Icons.tune,
                  PlaybackDemo(
                    kind: DemoKind.controls,
                    title: 'Player controls',
                    media: Media(url: mp4Sample),
                  ),
                ),
                tile(
                  'Hybrid rendering',
                  'Run the same MP4 controls on an Android platform view',
                  Icons.layers_outlined,
                  PlaybackDemo(
                    kind: DemoKind.controls,
                    title: 'Hybrid rendering',
                    media: Media(url: mp4Sample),
                    androidMode: AndroidViewMode.hybrid,
                  ),
                  androidOnly: true,
                ),
                tile(
                  'Playlist & previews',
                  'Resume, auto-advance, captions and seek previews',
                  Icons.playlist_play,
                  PlaybackDemo(
                    kind: DemoKind.playlist,
                    title: 'Playlist & previews',
                    media: Media(url: beeSample),
                  ),
                ),
                tile(
                  'Picture-in-Picture',
                  'Manual PiP and Android auto-entry',
                  Icons.picture_in_picture_alt_outlined,
                  PlaybackDemo(
                    kind: DemoKind.pip,
                    title: 'Picture-in-Picture',
                    media: Media(url: mp4Sample),
                  ),
                ),
                section('Streaming'),
                tile(
                  'Adaptive HLS',
                  'Select audio and video preferences',
                  Icons.high_quality_outlined,
                  PlaybackDemo(
                    kind: DemoKind.adaptive,
                    title: 'Adaptive HLS',
                    media: Media(
                      url: hlsSample,
                      headers: {'X-Demo-Header': 'kvideo-example'},
                    ),
                  ),
                ),
                tile(
                  'Live HLS',
                  'Watch a live channel without VOD seeking',
                  Icons.sensors,
                  PlaybackDemo(
                    kind: DemoKind.live,
                    title: 'Live HLS',
                    media: Media(url: liveSample),
                  ),
                ),
                tile(
                  'Adaptive DASH',
                  'Play an MPD manifest and inspect tracks',
                  Icons.stream,
                  PlaybackDemo(
                    kind: DemoKind.adaptive,
                    title: 'Adaptive DASH',
                    media: Media(url: dashSample),
                  ),
                  androidOnly: true,
                ),
                tile(
                  'Encrypted HLS',
                  'Play an AES-128 HLS stream',
                  Icons.enhanced_encryption_outlined,
                  PlaybackDemo(
                    kind: DemoKind.adaptive,
                    title: 'Encrypted HLS',
                    media: Media(url: aesHlsSample),
                  ),
                ),
                section('DRM, ads & offline'),
                tile(
                  _ios ? 'FairPlay' : 'Widevine',
                  'Configure a test stream and its license server',
                  Icons.lock_outline,
                  PlaybackDemo(
                    kind: DemoKind.drm,
                    title: _ios ? 'FairPlay' : 'Widevine',
                    media: _ios
                        ? Media(
                            url: fairPlaySample,
                            drmLicenseUrl: fairPlayLicense,
                            drmCertificate: fairPlayCertificate,
                          )
                        : Media(
                            url: widevineSample,
                            drmLicenseUrl: widevineLicense,
                          ),
                  ),
                ),
                tile(
                  'IMA pre-roll',
                  'Native ad UI and ad status events',
                  Icons.ondemand_video,
                  PlaybackDemo(
                    kind: DemoKind.ads,
                    title: 'IMA pre-roll',
                    media: Media(url: mp4Sample, imaTagUrl: imaTagSample),
                  ),
                ),
                if (_library case final library?)
                  tile(
                    'Offline library',
                    'Download, restore, play offline and remove',
                    Icons.download_outlined,
                    DownloadsDemo(
                      library: library,
                      onPlay: (uri, title, {required secureSurface}) => _open(
                        PlaybackDemo(
                          kind: DemoKind.offline,
                          title: title,
                          media: Media(url: uri),
                          androidMode: secureSurface
                              ? AndroidViewMode.hybrid
                              : AndroidViewMode.texture,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
