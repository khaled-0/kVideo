# Offline downloads

[Home](../README.md) · [Playback](playback.md) · [Streaming, DRM & ads](streaming.md)

`DownloadManagerApi` manages downloads separately from `PlayerController`. Use an unprotected HLS source for downloads on both platforms. Android stores downloads in a Media3 cache. iOS uses VidLoader to store each download as a local HLS asset. Streaming a video on Android does not add it to the download cache.

On Android, kVideo runs downloads in the app process without a foreground service or notification. Transfers can continue while the process is alive, but Android can stop it. Pending downloads can resume when kVideo initializes again.

## Queue and monitor

```dart
final downloads = DownloadManagerApi();
final id = await downloads.download(Media(url: hlsUrl), 'episode-42');
```

Use a stable custom ID for each item. To let the API generate an ID, pass `null`. A return value with an ID does not mean the download is complete. Handle both a `null` result and platform errors.

To restore the offline library, call `getAllDownloads()`. Call `getStatusFor(id)` for each ID in the list.

1. Implement `DownloadEventListener` to receive download updates.
2. Register one listener per Flutter engine with `DownloadEventListener.setUp(listener)`.
3. Use the download ID in `onProgress`, `onCompletion`, `onError`, and `onRemoved` to update the matching item.
4. When the listener's owner stops, remove the listener with `DownloadEventListener.setUp(null)`.

Use `DownloadStatus.finished` or `onCompletion` to identify playable downloads. Do not use the progress percentage for this check.

## Play a completed download

```dart
Future<bool> playDownload(PlayerController controller, String id) async {
  final download = await DownloadManagerApi().getStatusFor(id);
  if (download == null || download.status != DownloadStatus.finished) {
    return false;
  }
  final uri = download.localUri;
  if (uri == null || uri.isEmpty) return false;
  await controller.play(Media(url: uri));
  return true;
}
```

On Android, `localUri` is the **original URL**, not a file path. Media3 uses this URL as the cache key. On iOS, `localUri` is the local URI of the downloaded asset.

Pass `localUri` to `Media` without changes on either platform. Test playback in airplane mode on both platforms.

## Headers and removal

- **Android:** The downloader ignores `Media.headers` for individual downloads. If you need headers, call `setAndroidDataSourceHeaders(...)` before you queue a download. This method updates a shared map. Do not use it to isolate accounts or origins.
- **iOS:** Pass headers in `Media.headers`. The downloader does not support offline FairPlay licensing.

Call `remove(id)` to remove a download. Use listener events or refresh the download list to check the result. On iOS, the `remove` future may not complete for an active or missing download. Do not block the UI while you wait for this future.

`removeAll()` deletes all downloads. Call it only when the user explicitly requests this action.
