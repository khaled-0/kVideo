import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:kvideo/kvideo.dart';

import 'demo_sources.dart';

class DownloadsDemo extends StatefulWidget {
  const DownloadsDemo({super.key, required this.library, required this.onPlay});

  final OfflineLibrary library;
  final void Function(
    String localUri,
    String title, {
    required bool secureSurface,
  })
  onPlay;

  @override
  State<DownloadsDemo> createState() => _DownloadsDemoState();
}

class _DownloadsDemoState extends State<DownloadsDemo> {
  final _customId = TextEditingController();
  OfflineLibrary get _library => widget.library;

  bool get _android => defaultTargetPlatform == TargetPlatform.android;
  bool get _supported =>
      !kIsWeb && (_android || defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    if (_supported) unawaited(_library.refresh());
  }

  @override
  void dispose() {
    _customId.dispose();
    super.dispose();
  }

  Future<void> _configure({required bool widevine}) async {
    final media = await editMedia(
      context,
      Media(
        url: widevine ? widevineSample : hlsSample,
        drmLicenseUrl: widevine ? widevineLicense : null,
      ),
      license: widevine,
      showStart: false,
      urlLabel: widevine ? 'Widevine manifest URL' : 'HLS playlist URL',
    );
    if (!mounted || media == null) return;
    if (widevine && (media.drmLicenseUrl?.trim().isEmpty ?? true)) {
      _library.report('Enter a license URL that supports offline Widevine.');
      return;
    }
    await _queue(media);
  }

  Future<void> _queue(Media media) {
    final id = _customId.text.trim();
    return _library.queue(media, id.isEmpty ? null : id);
  }

  Future<void> _confirmRemoveAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove all downloads?'),
        content: const Text(
          'This cancels transfers and deletes saved videos from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep downloads'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove all'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) await _library.removeAll();
  }

  @override
  Widget build(BuildContext context) {
    if (!_supported) {
      return Scaffold(
        appBar: AppBar(title: const Text('Offline library')),
        body: const Center(
          child: Text('Downloads are available on Android and iOS.'),
        ),
      );
    }
    return ListenableBuilder(
      listenable: _library,
      builder: (context, _) {
        final editing = !_library.queueing && !_library.removingAll;
        final items = _library.items.entries.toList();
        return Scaffold(
          appBar: AppBar(
            title: const Text('Offline library'),
            actions: [
              IconButton(
                tooltip: 'Refresh downloads',
                onPressed: _library.refreshing ? null : _library.refresh,
                icon: const Icon(Icons.refresh),
              ),
              IconButton(
                tooltip: 'Remove all downloads',
                onPressed: editing && items.isNotEmpty
                    ? _confirmRemoveAll
                    : null,
                icon: const Icon(Icons.delete_sweep_outlined),
              ),
            ],
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(
                      'Add a download',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _customId,
                      enabled: editing,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        labelText: 'Download ID (optional)',
                        hintText: 'Leave blank to generate an ID',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        FilledButton.tonal(
                          onPressed: editing
                              ? () => _queue(Media(url: hlsSample))
                              : null,
                          child: const Text('HLS sample'),
                        ),
                        FilledButton.tonal(
                          onPressed: editing
                              ? () => _queue(Media(url: aesHlsSample))
                              : null,
                          child: const Text('AES-128 HLS sample'),
                        ),
                        OutlinedButton(
                          onPressed: editing
                              ? () => _configure(widevine: false)
                              : null,
                          child: const Text('Custom HLS'),
                        ),
                        if (_android)
                          OutlinedButton(
                            onPressed: editing
                                ? () => _configure(widevine: true)
                                : null,
                            child: const Text('Configure offline Widevine'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _android
                          ? 'Widevine needs a server that issues persistent offline licenses.'
                          : 'Offline FairPlay is not supported on iOS.',
                    ),
                    const Text('Use test streams and harmless headers only.'),
                    const SizedBox(height: 24),
                    Text(
                      'Downloads',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    if (_library.refreshing)
                      const LinearProgressIndicator(
                        semanticsLabel: 'Refreshing downloads',
                      ),
                    if (_library.queueing) const Text('Queuing download…'),
                    if (_library.removingAll)
                      const Text('Removing all downloads…'),
                    if (_library.message case final message?)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          message,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    if (items.isEmpty && !_library.refreshing)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'No downloads. Choose a sample or add a test URL.',
                        ),
                      ),
                    for (final MapEntry(:key, :value) in items)
                      _downloadCard(key, value),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _downloadCard(String id, DownloadData data) {
    final removing = _library.removingAll || _library.removing.contains(id);
    final localUri = data.localUri;
    final playable =
        !removing &&
        data.status == DownloadStatus.finished &&
        localUri != null &&
        localUri.trim().isNotEmpty;
    final segments = Uri.tryParse(data.originUri ?? '')?.pathSegments;
    final title =
        segments != null && segments.isNotEmpty && segments.last.isNotEmpty
        ? segments.last
        : id;
    final progress = data.progress;
    final percent = progress == null || progress < 0
        ? null
        : progress.clamp(0, 100);
    final status = removing
        ? 'Removing…'
        : switch (data.status) {
            DownloadStatus.finished =>
              playable ? 'Ready to play' : 'Finished without a playback URI',
            DownloadStatus.error => 'Failed: ${data.error ?? 'Unknown error'}',
            DownloadStatus.downloading =>
              percent == null ? 'Downloading' : 'Downloading · $percent%',
            _ => 'Queued or preparing',
          };
    return Card(
      key: ValueKey(id),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            Text('ID: $id'),
            Text(status),
            if (!removing && data.status == DownloadStatus.downloading)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: LinearProgressIndicator(
                  value: percent == null ? null : percent / 100,
                  semanticsLabel: 'Download progress',
                ),
              ),
            Wrap(
              spacing: 8,
              children: [
                if (playable)
                  FilledButton.tonalIcon(
                    onPressed: () =>
                        widget.onPlay(localUri, title, secureSurface: _android),
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Play offline'),
                  ),
                TextButton.icon(
                  onPressed: removing ? null : () => _library.remove(id),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Remove'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Owns the download listener. Create one per mobile app, not per route.
class OfflineLibrary extends ChangeNotifier implements DownloadEventListener {
  OfflineLibrary() {
    DownloadEventListener.setUp(this);
  }
  static const _removeTimeout = Duration(seconds: 3);

  final _api = DownloadManagerApi();
  final items = <String, DownloadData>{};
  final removing = <String>{};
  bool removingAll = false;
  bool queueing = false;
  String? message;
  Set<String>? _changedDuringRefresh;
  Future<void>? _refreshTask;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    DownloadEventListener.setUp(null);
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  bool get refreshing => _changedDuringRefresh != null;

  void report(String error) {
    message = error;
    notifyListeners();
  }

  Future<void> refresh() => _refreshTask ??= _restore().whenComplete(() {
    _refreshTask = null;
  });

  Future<void> _restore() async {
    final changed = _changedDuringRefresh = <String>{};
    message = null;
    notifyListeners();
    try {
      final ids = (await _api.getAllDownloads()).toSet();
      for (final id in ids) {
        try {
          final data = await _api.getStatusFor(id);
          if (changed.contains(id)) continue;
          if (data != null) {
            // Prefer the event's detailed error over Android's failure code.
            if (data.status == DownloadStatus.error) {
              data.error = items[id]?.error ?? data.error;
            }
            items[id] = data;
          } else if (!_keepMissingError(id)) {
            items.remove(id);
          }
        } catch (error) {
          message = 'Could not restore download $id: $error';
        }
      }
      items.removeWhere(
        (id, _) =>
            !ids.contains(id) &&
            !changed.contains(id) &&
            !_keepMissingError(id),
      );
    } catch (error) {
      message = 'Could not restore downloads: $error';
    } finally {
      _changedDuringRefresh = null;
      notifyListeners();
    }
  }

  bool _keepMissingError(String id) =>
      !removingAll &&
      !removing.contains(id) &&
      items[id]?.status == DownloadStatus.error;

  Future<void> queue(Media media, String? customId) async {
    if (queueing || removingAll) return;
    queueing = true;
    message = null;
    notifyListeners();
    try {
      if (customId != null &&
          (items.containsKey(customId) ||
              removing.contains(customId) ||
              await _api.getStatusFor(customId) != null)) {
        report(
          'Download ID "$customId" already exists. Remove it before reusing it.',
        );
        return;
      }
      final id = await _api.download(media, customId);
      if (id == null || id.isEmpty) {
        report('The download could not be queued. Check the test URL.');
        return;
      }
      _changedDuringRefresh?.add(id);
      items
              .putIfAbsent(
                id,
                () => DownloadData(id: id, status: DownloadStatus.waiting),
              )
              .originUri ??=
          media.url;
    } catch (error) {
      report('Could not queue download: $error');
    } finally {
      queueing = false;
      notifyListeners();
    }
  }

  Future<void> remove(String id) async {
    if (removingAll || !removing.add(id)) return;
    message = null;
    notifyListeners();
    try {
      // A failed preparation can have an event row but no native download.
      if (await _api.getStatusFor(id) == null) {
        onRemoved(id);
        return;
      }
      var timedOut = false;
      try {
        await _api.remove(id).timeout(_removeTimeout);
      } on TimeoutException {
        // iOS can remove the item without ever replying to this call.
        timedOut = true;
      }
      await _refreshTask;
      await refresh();
      if (timedOut && items.containsKey(id)) {
        report('Removal of $id was not confirmed. Refresh to check again.');
      }
    } catch (error) {
      report('Could not remove $id: $error');
    } finally {
      removing.remove(id);
      notifyListeners();
    }
  }

  Future<void> removeAll() async {
    if (queueing || removingAll) return;
    removingAll = true;
    message = null;
    notifyListeners();
    try {
      await _api.removeAll().timeout(_removeTimeout);
      await _refreshTask;
      await refresh();
    } catch (error) {
      report('Could not confirm removal of all downloads: $error');
    } finally {
      removingAll = false;
      notifyListeners();
    }
  }

  void _update(String id, DownloadData data) {
    _changedDuringRefresh?.add(id);
    data.originUri = items[id]?.originUri;
    items[id] = data;
    notifyListeners();
  }

  @override
  void onProgress(String id, int progress) {
    final status = items[id]?.status;
    if (status == DownloadStatus.finished || status == DownloadStatus.error) {
      return;
    }
    _update(
      id,
      DownloadData(
        id: id,
        status: progress == 0
            ? DownloadStatus.waiting
            : DownloadStatus.downloading,
        progress: progress,
      ),
    );
  }

  @override
  void onCompletion(String id, String location) {
    _update(
      id,
      DownloadData(id: id, status: DownloadStatus.finished, localUri: location),
    );
  }

  @override
  void onError(String id, String error) {
    _update(
      id,
      DownloadData(id: id, status: DownloadStatus.error, error: error),
    );
  }

  @override
  void onRemoved(String id) {
    _changedDuringRefresh?.add(id);
    items.remove(id);
    notifyListeners();
  }
}
