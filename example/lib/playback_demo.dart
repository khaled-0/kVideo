import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kvideo/gen/pigeon.g.dart' show PiPMode;
import 'package:kvideo/kvideo.dart';

import 'demo_sources.dart';

const beeSample =
    'https://flutter.github.io/assets-for-api-docs/assets/videos/bee.mp4';

enum DemoKind { controls, playlist, adaptive, live, drm, ads, pip, offline }

class PlaybackDemo extends StatefulWidget {
  const PlaybackDemo({
    super.key,
    required this.kind,
    required this.title,
    required this.media,
    this.androidMode,
  });

  final DemoKind kind;
  final String title;
  final Media media;
  final AndroidViewMode? androidMode;

  @override
  State<PlaybackDemo> createState() => _PlaybackDemoState();
}

class _PlaybackDemoState extends State<PlaybackDemo> {
  static const _pipChannel = MethodChannel('kvideo_example/pip');
  late final PlayerController _player;
  late final Future<void> _ready;
  late final List<Media> _queue;
  late final AppLifecycleListener _lifecycle;
  late final Listenable _readout;
  PlayerState get _state => _player.state;
  DemoKind get _kind => widget.kind;
  bool get _playlist => _kind == DemoKind.playlist;
  bool get _live => _kind == DemoKind.live;
  bool get _ads => _kind == DemoKind.ads;
  bool get _drm => _kind == DemoKind.drm;
  bool get _ios => defaultTargetPlatform == TargetPlatform.iOS;
  bool get _canEdit => !_playlist && _kind != DemoKind.offline;
  int _index = 0;
  Media get _media => _queue[_index];
  final _saved = <int, int>{};
  Future<void>? _inFlight;
  bool _active = false;
  bool _started = false;
  bool _fullscreen = false;
  bool _captions = true;
  bool _autoPiP = false;
  bool _hasProgress = false;
  int _pipCapability = 0;
  BoxFitMode _fit = BoxFitMode.fit;
  String? _failure;
  double? _scrubSeconds;

  @override
  void initState() {
    super.initState();
    _queue = [widget.media, if (_playlist) Media(url: mp4Sample)];
    _player = PlayerController(
      androidViewMode:
          widget.androidMode ??
          (_drm || _ads ? AndroidViewMode.hybrid : AndroidViewMode.texture),
    );
    _readout = Listenable.merge([
      _state.status,
      _state.progress,
      _state.duration,
      _state.buffer,
      _state.speed,
      _state.error,
      _state.pipMode,
      _state.ima,
    ]);
    _state.status.addListener(_onStatus);
    _state.progress.addListener(_onProgress);
    _lifecycle = AppLifecycleListener(onHide: _onHide);
    _ready = _initialize();
  }

  Future<void> _initialize() async {
    await _player.initialize(
      configuration: PlayerConfiguration(
        initializeIMA: _ads,
        seekConfig: SeekConfig(seekBackMs: 5000, seekForwardMs: 10000),
        bufferingConfig: BufferingConfig(
          minPlaybackBufferMs: 1500,
          minBufferMs: 10000,
          maxBufferMs: 30000,
        ),
      ),
    );
    if (_kind == DemoKind.pip) {
      try {
        _pipCapability = await _pipChannel.invokeMethod<int>('capability') ?? 0;
      } on PlatformException {
        _pipCapability = 0;
      } on MissingPluginException {
        _pipCapability = 0;
      }
    }
  }

  void _onProgress() => _hasProgress = _active;

  void _onStatus() {
    if (!_active || !mounted) return;
    switch (_state.status.value) {
      case PlaybackStatus.playing:
        _started = true;
      case PlaybackStatus.finished when _started:
        if (_inFlight != null) return;
        _started = false;
        _saved.remove(_index);
        if (_playlist && _index + 1 < _queue.length) {
          unawaited(_play(_index + 1, saveCurrent: false));
        }
      default:
        break;
    }
  }

  void _onHide() {
    // Feed previews should not keep playing after the app goes off screen.
    if (!_playlist) return;
    unawaited(_pausePreview());
  }

  Future<void> _pausePreview() async {
    await _inFlight;
    if (!mounted ||
        !_active ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      return;
    }
    if (_state.pipMode.value case PiPMode.active || PiPMode.parent) return;
    await _run(_player.pause);
  }

  Future<void> _run(Future<void> Function() command) async {
    if (!mounted || _inFlight != null) return;
    setState(() {
      _failure = null;
      _inFlight = Future.sync(command);
    });
    try {
      await _inFlight;
    } catch (error) {
      if (mounted) setState(() => _failure = 'Player command failed: $error');
    } finally {
      if (mounted) {
        setState(() => _inFlight = null);
        _onStatus();
      }
    }
  }

  Future<void> _play(
    int index, {
    bool saveCurrent = true,
    bool fromStart = false,
  }) => _run(() async {
    if (_playlist &&
        saveCurrent &&
        _active &&
        _hasProgress &&
        _state.status.value != PlaybackStatus.finished) {
      _saved[_index] = _state.progress.value.inSeconds;
    }
    if (fromStart) _saved.remove(index);
    _index = index;
    _active = true;
    _started = false;
    _hasProgress = false;
    _scrubSeconds = null;
    final media = _media;
    try {
      await _player.play(
        Media(
          url: media.url,
          headers: media.headers,
          drmLicenseUrl: media.drmLicenseUrl,
          drmCertificate: media.drmCertificate,
          imaTagUrl: media.imaTagUrl,
          startFromSecond: _live
              ? null
              : _saved[index] ?? media.startFromSecond,
        ),
      );
    } catch (_) {
      _active = false;
      rethrow;
    }
  });

  Future<void> _edit() async {
    final media = await editMedia(
      context,
      _media,
      license: _drm,
      certificate: _drm && _ios,
      adTag: _ads,
      showStart: !_live,
    );
    if (mounted && media != null) setState(() => _queue[_index] = media);
  }

  Future<void> _disposePlayer() async {
    try {
      await _ready;
    } catch (_) {
      // Initialization may have created a native instance before it failed.
    }
    try {
      await _inFlight;
    } catch (_) {
      // The command was already handled by _run.
    }
    try {
      await _player.dispose();
    } catch (error) {
      debugPrint('Player cleanup: $error');
    }
  }

  @override
  void dispose() {
    if (_autoPiP) PlayerController.setAutoEnterPiP(false);
    _lifecycle.dispose();
    _state.status.removeListener(_onStatus);
    _state.progress.removeListener(_onProgress);
    unawaited(_disposePlayer());
    super.dispose();
  }

  void _setFullscreen(bool value) => setState(() => _fullscreen = value);

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: !_fullscreen,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && _fullscreen) _setFullscreen(false);
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        leading: _fullscreen
            ? IconButton(
                tooltip: 'Exit fullscreen',
                onPressed: () => _setFullscreen(false),
                icon: const Icon(Icons.fullscreen_exit),
              )
            : null,
      ),
      body: SafeArea(
        child: FutureBuilder<void>(
          future: _ready,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Could not initialize the player. Reopen this demo to retry.\n${snapshot.error}',
                  ),
                ),
              );
            }
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'Initializing video player',
                ),
              );
            }
            return LayoutBuilder(
              builder: (context, viewport) {
                final width = _fullscreen
                    ? viewport.maxWidth
                    : viewport.maxWidth.clamp(0.0, 760.0).toDouble();
                final padding = _fullscreen ? 0.0 : 16.0;
                return SingleChildScrollView(
                  child: Center(
                    child: SizedBox(
                      width: width,
                      child: Padding(
                        padding: EdgeInsets.all(padding),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Same slot and controller in both layouts: no second native view.
                            SizedBox(
                              height: _fullscreen
                                  ? viewport.maxHeight
                                  : (width - 2 * padding).clamp(
                                          0,
                                          double.infinity,
                                        ) *
                                        9 /
                                        16,
                              child: ColoredBox(
                                color: Colors.black,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    PlayerView(_player),
                                    if (_playlist && _index == 0 && _captions)
                                      ValueListenableBuilder<Duration>(
                                        valueListenable: _state.progress,
                                        builder: (_, position, _) {
                                          if (!_active || !_hasProgress) {
                                            return const SizedBox();
                                          }
                                          final caption =
                                              switch (position.inSeconds) {
                                                1 => '[Birds chirping]',
                                                3 => '[Buzzing]',
                                                _ => '',
                                              };
                                          return Align(
                                            alignment: Alignment.bottomCenter,
                                            child: Padding(
                                              padding: const EdgeInsets.all(8),
                                              child: Text(
                                                caption,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  backgroundColor:
                                                      Colors.black87,
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            if (!_fullscreen) ...[
                              const SizedBox(height: 12),
                              Text(_description),
                              ListenableBuilder(
                                listenable: _readout,
                                builder: _controls,
                              ),
                              if (_kind == DemoKind.adaptive || _drm) _tracks(),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    ),
  );

  String get _description => switch (_kind) {
    DemoKind.controls =>
      _ios
          ? 'Native iOS view · Flutter controls'
          : 'Android ${_player.androidViewMode.name} rendering · Flutter controls',
    DemoKind.adaptive =>
      'Track choices appear after the stream loads. Video choices are preferences or limits, not exact renditions.',
    DemoKind.live => 'Live channel · No VOD seeking or saved start position.',
    DemoKind.drm when _ios =>
      'Use a FairPlay test stream, a current certificate and a raw SPC → raw CKC endpoint. The public preset may require replacement.',
    DemoKind.drm =>
      'Widevine uses Android hybrid rendering for secure output. Try your test asset on a compatible physical device.',
    DemoKind.ads =>
      'Google IMA pre-roll · Use the native skip button when it appears.',
    DemoKind.offline =>
      'Playing the saved URI without an online fallback. Try it in airplane mode.',
    DemoKind.pip =>
      'Start playback before entering PiP. Android 12+ can enter when you leave the app.',
    DemoKind.playlist =>
      'One player for two clips. Switch clips to save your place for this session, or let the queue advance on completion.',
  };

  Widget _controls(BuildContext context, Widget? _) {
    final status = _state.status.value;
    final playing = _active && status == PlaybackStatus.playing;
    final paused = _active && status == PlaybackStatus.paused;
    final busy = _inFlight != null;
    final duration = _state.duration.value.inSeconds;
    final position = !_active
        ? 0
        : _hasProgress
        ? _state.progress.value.inSeconds
        : _saved[_index] ?? _media.startFromSecond ?? 0;
    final canSeek = !busy && !_live && _active && _started && duration > 0;
    final ad = _state.ima.value;
    final playbackFailed = _active && _state.error.value != null;
    final error = _failure ?? (playbackFailed ? 'Playback failed' : null);
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        if (_playlist)
          Text(
            'Clip ${_index + 1} of ${_queue.length} · ${_index == 0 ? 'Bumblebee' : 'Stock video'}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        Text(
          '${_live ? 'Live · ' : ''}${_active ? status.name : 'Ready'} · ${_state.speed.value}×',
        ),
        if (_ads) Text('IMA: ${ad?.status?.name ?? 'No ad event yet'}'),
        if (_kind == DemoKind.pip)
          Text(
            _pipCapability == 0
                ? 'PiP is unavailable on this device.'
                : 'PiP: ${_state.pipMode.value.name}',
          ),
        if (error != null)
          Semantics(
            liveRegion: true,
            child: Text(error, style: TextStyle(color: colors.error)),
          ),
        if (_active && _hasProgress)
          Text(
            '${_clock(position)}${!_live && duration > 0 ? ' / ${_clock(duration)}' : ''} · '
            '${_ios ? 'Buffered ahead' : 'Buffered position'}: ${_clock(_state.buffer.value.inSeconds)}',
          ),
        if (!_live && _active && _started && duration > 0)
          Slider(
            value: (_scrubSeconds ?? position.toDouble()).clamp(
              0.0,
              duration.toDouble(),
            ),
            max: duration.toDouble(),
            label: _clock((_scrubSeconds ?? position).round()),
            semanticFormatterCallback: (value) => _clock(value.round()),
            onChanged: canSeek
                ? (value) => setState(() => _scrubSeconds = value)
                : null,
            onChangeEnd: canSeek
                ? (value) {
                    setState(() => _scrubSeconds = null);
                    unawaited(
                      _run(
                        () => _player.seekTo(
                          Duration(milliseconds: (value * 1000).round()),
                        ),
                      ),
                    );
                  }
                : null,
          ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            FilledButton.icon(
              onPressed: busy
                  ? null
                  : () => playing
                        ? _run(_player.pause)
                        : paused && error == null
                        ? _run(_player.resume)
                        : _play(_index),
              icon: Icon(playing ? Icons.pause : Icons.play_arrow),
              label: Text(
                playing
                    ? 'Pause'
                    : paused && error == null
                    ? 'Resume'
                    : error != null
                    ? 'Retry'
                    : _kind == DemoKind.offline
                    ? 'Play download'
                    : 'Play sample',
              ),
            ),
            if (_active)
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () => _run(() async {
                        _active = false;
                        _started = false;
                        _hasProgress = false;
                        _scrubSeconds = null;
                        await _player.play(null);
                      }),
                child: Text(_ios ? 'Stop (pauses on iOS)' : 'Stop'),
              ),
            if (canSeek) ...[
              OutlinedButton(
                onPressed: () => _run(_player.seekBack),
                child: const Text('−5 s'),
              ),
              OutlinedButton(
                onPressed: () => _run(_player.seekForward),
                child: const Text('+10 s'),
              ),
            ],
            if (_canEdit)
              OutlinedButton(
                onPressed: busy ? null : _edit,
                child: const Text('Edit test source'),
              ),
            if (_canEdit && _active)
              OutlinedButton(
                onPressed: busy ? null : () => _play(_index),
                child: const Text('Reload source'),
              ),
            OutlinedButton.icon(
              onPressed: () => _setFullscreen(true),
              icon: const Icon(Icons.fullscreen),
              label: const Text('Fullscreen'),
            ),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => _run(() async {
                      final fit = _fit == BoxFitMode.fit
                          ? BoxFitMode.fill
                          : BoxFitMode.fit;
                      await _player.setFit(fit);
                      if (mounted) setState(() => _fit = fit);
                    }),
              child: Text(_fit == BoxFitMode.fit ? 'Fit → Fill' : 'Fill → Fit'),
            ),
            if (!_live && !_ads)
              PopupMenuButton<double>(
                enabled: !busy && _active,
                tooltip: 'Playback speed',
                initialValue: _state.speed.value,
                onSelected: (speed) =>
                    _run(() => _player.setPlaybackSpeed(speed)),
                itemBuilder: (_) => [
                  for (final speed in [0.5, 1.0, 1.5, 2.0])
                    PopupMenuItem(value: speed, child: Text('$speed×')),
                ],
                child: const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('Speed'),
                ),
              ),
            if (_kind == DemoKind.pip && _pipCapability > 0)
              OutlinedButton(
                onPressed: playing && !busy
                    ? () => _run(_player.enterPiPMode)
                    : null,
                child: const Text('Enter PiP'),
              ),
            if (_playlist) ...[
              OutlinedButton(
                onPressed: busy || _index == 0 ? null : () => _play(_index - 1),
                child: const Text('Previous clip'),
              ),
              OutlinedButton(
                onPressed: busy || _index + 1 == _queue.length
                    ? null
                    : () => _play(_index + 1),
                child: const Text('Next clip'),
              ),
              OutlinedButton(
                onPressed: busy ? null : () => _play(_index, fromStart: true),
                child: const Text('From start'),
              ),
            ],
          ],
        ),
        if (_pipCapability == 2)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Auto-enter PiP on app leave'),
            value: _autoPiP,
            onChanged: playing || _autoPiP
                ? (enabled) {
                    PlayerController.setAutoEnterPiP(enabled);
                    setState(() => _autoPiP = enabled);
                  }
                : null,
          ),
        if (_playlist && _index == 0) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('App captions'),
            value: _captions,
            onChanged: (value) => setState(() => _captions = value),
          ),
          const Text('App-provided seek previews'),
          Wrap(
            spacing: 8,
            children: [
              for (final second in [0, 3])
                OutlinedButton(
                  onPressed: canSeek
                      ? () => _run(
                          () => _player.seekTo(Duration(seconds: second)),
                        )
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Image.asset(
                          'assets/bee-$second.jpg',
                          width: 96,
                          excludeFromSemantics: true,
                        ),
                        Text('Jump to ${_clock(second)}'),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _tracks() => ValueListenableBuilder<List<TrackData>>(
    valueListenable: _state.tracks,
    builder: (context, tracks, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 32),
        Text(
          'Track preferences',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (tracks.isEmpty) const Text('Play a stream to load its tracks.'),
        for (final type in [TrackType.audio, TrackType.video])
          if (tracks.any((track) => track.type == type)) ...[
            Text(type == TrackType.audio ? 'Audio' : 'Video'),
            Wrap(
              spacing: 8,
              children: [
                if (type == TrackType.video)
                  OutlinedButton(
                    onPressed: _inFlight != null || !_active
                        ? null
                        : () => _run(() => _player.setTrackPreference(null)),
                    child: const Text('Automatic video'),
                  ),
                for (final track in tracks.where((track) => track.type == type))
                  OutlinedButton(
                    onPressed: _inFlight != null || !_active
                        ? null
                        : () => _run(() => _player.setTrackPreference(track)),
                    child: Text(_trackLabel(track)),
                  ),
              ],
            ),
          ],
      ],
    ),
  );
}

String _trackLabel(TrackData track) {
  final parts = <String>[
    if (track.label case final label? when label.isNotEmpty) label,
    if (track.language case final language? when language.isNotEmpty) language,
    if (track.height case final height? when height > 0) '${height}p',
    if (track.bitrate case final bitrate? when bitrate > 0)
      '${bitrate ~/ 1000} kb/s',
  ];
  return parts.isEmpty
      ? '${track.type?.name ?? 'Track'} ${track.id ?? ''}'
      : parts.join(' · ');
}

String _clock(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
