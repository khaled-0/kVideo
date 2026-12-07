# Offline downloads

[Home](../README.md) · [Playback](playback.md) · [Streaming, DRM & ads](streaming.md)

`DownloadManagerApi` manages downloads separately from `PlayerController`. Both platforms support HLS downloads, including full-segment AES-128. Android uses Media3 and also supports offline Widevine. iOS uses VidLoader for HLS; offline FairPlay is not supported. Streaming on Android does not add media to the download cache.

On Android, kVideo runs downloads in the app process without a foreground service or notification. Transfers can continue while the process is alive, but Android can stop it. Once a transfer is queued in Media3, it can resume when kVideo initializes again. If Android kills the process before Widevine license preparation finishes, queue the download again.

## Queue and monitor

```dart
final downloads = DownloadManagerApi();
final id = await downloads.download(Media(url: hlsUrl), 'episode-42');
```

Use a stable custom ID for each item, or pass `null` to generate one. On Android, remove an existing download before reusing its ID. A returned ID does not mean the download is complete. Handle a `null` result, platform errors, and errors reported via `onError` during preparation or transfer.

To restore the offline library, call `getAllDownloads()`. Call `getStatusFor(id)` for each ID in the list. On Android, preparation errors appear as `DownloadStatus.error` until removed or until the app process exits. Removing an item during preparation cancels its active manifest or license requests.

1. Implement `DownloadEventListener` to receive download updates.
2. Register one listener per Flutter engine with `DownloadEventListener.setUp(listener)`.
3. Use the download ID in `onProgress`, `onCompletion`, `onError`, and `onRemoved` to update the matching item.
4. When the listener's owner stops, remove the listener with `DownloadEventListener.setUp(null)`.

Use `DownloadStatus.finished` or `onCompletion` to identify playable downloads. Do not use the progress percentage for this check.

## Play a completed download

```dart
final download = await downloads.getStatusFor(id);
final localUri = download?.localUri;
if (download?.status == DownloadStatus.finished && localUri != null) {
  await controller.play(Media(url: localUri));
}
```

You can also pass the `location` from `onCompletion` directly to `Media.url`. On iOS it is a local asset URI. On Android it is a kVideo URI that resolves to the saved request, cached media, and offline license. Pass the URI back unchanged; it is not a file path on Android and does not fall back to streaming. Test in airplane mode.

## HTTP headers

Pass headers in `Media.headers`. Android sends the same headers to manifests, playlists, segments, HLS AES-128 keys, and Widevine license servers, including on other hosts and redirect targets. Only use sensitive headers with trusted streams and license URLs. Android encrypts the header snapshot using Android Keystore so a queued transfer can resume. If the credentials expire, remove and re-add the download.

## Android offline Widevine

```dart
final id = await DownloadManagerApi().download(
  Media(
    url: dashUrl,
    headers: {'Authorization': 'Bearer $mediaToken'},
    drmLicenseUrl: licenseUrl,

  ),
  'episode-42',
);
```

Use DASH or supported fMP4 HLS with Widevine init data available during preparation. The license server must issue a persistent offline license with all keys needed for the downloaded content. Use `AndroidViewMode.hybrid` for licenses or devices that require a secure decoder surface. If the license expires, remove and re-download the item while online. Android attempts to release the offline license when its download is removed.

## Removal

Call `remove(id)` to remove a download. Use listener events or refresh the download list to check the result. On iOS, the `remove` future may not complete for an active or missing download. Do not block the UI while you wait for this future.

`removeAll()` deletes all downloads. Call it only when the user explicitly requests this action.
