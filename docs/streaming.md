# Streaming, tracks, DRM & ads

[Home](../README.md) · [Playback](playback.md) · [Downloads](downloads.md)

## Media sources and resume position

Use an HLS manifest over HTTPS for adaptive streaming on Android and iOS. Only Android supports DASH. Both platforms can play supported progressive MP4 files.

`startFromSecond` specifies the playback position in whole seconds. `SeekConfig` and `BufferingConfig` use milliseconds. `seekTo` takes a `Duration` and sends milliseconds to the native player.

Android uses all three buffer settings. iOS uses only `maxBufferMs`. It rounds the value down to whole seconds and uses it as the preferred forward buffer duration.

```dart
await controller.play(Media(
  url: playbackUrl, // Resolved by your app for the current item.
  headers: playbackHeaders,
  startFromSecond: savedPosition.inSeconds,
));
```

Restore a saved position only if the source supports seeking. Before release, test live streams and the CDN request flow on both platforms.

Do not hardcode tokens or log signed URLs. The Android player currently logs the `Media` object. Remove or redact this log before you pass production credentials or signed URLs to the player.

## Audio and quality selection

Build the menu from `controller.state.tracks` after playback starts. Do not assume that `getTracks()` returns tracks immediately after `play()`. The native engines report tracks asynchronously and may return different metadata for the same source. Use the `TrackData` values for the current item:

```dart
final tracks = controller.state.tracks.value;
final audioTracks = tracks.where((track) => track.type == TrackType.audio);
final videoTracks = tracks.where((track) => track.type == TrackType.video);

// In the selection callback, pass the TrackData from that menu.
await controller.setTrackPreference(selectedTrack);
```

Video settings can specify preferences or limits. They do not force an exact rendition. `setTrackPreference(null)` requests automatic **video** selection. It does not reset audio. On Android, the reset clears video overrides and size limits, but an earlier bitrate cap may remain. Do not label this as a full track reset.

## DRM

| Platform | `Media` fields | Integration notes |
| --- | --- | --- |
| Android / Widevine | `url`, `drmLicenseUrl`, optional `headers` | The player sends `headers` with media and Widevine key requests. Texture rendering requests Widevine L3. Use hybrid rendering if the stream requires secure output or L1. Test that stream on a physical device. |
| iOS / FairPlay | `url`, `drmLicenseUrl`, `drmCertificate`, optional `headers` | The certificate may be an HTTPS URL or Base64 data. The loader posts raw SPC bytes as `application/octet-stream` and expects raw CKC bytes. The player uses `Media.headers` for media requests. It does not use them for certificate or license requests. |

Select the source and license settings for the current platform. Pass these values to `Media`. The FairPlay loader does not support custom license headers or a license response wrapped in JSON.

Test your stream and license requests on physical devices that meet your hardware requirements. For Android offline Widevine, see [Offline downloads](downloads.md#android-offline-widevine). Offline FairPlay is not supported.

## Google IMA ads

Set `initializeIMA: true` when you initialize the controller. Set `imaTagUrl` on the `Media` item. On Android, use hybrid rendering so the native IMA ad UI can appear above the video.

```dart
final controller = PlayerController(androidViewMode: AndroidViewMode.hybrid);
await controller.initialize(
  configuration: PlayerConfiguration(initializeIMA: true),
);
// Mount PlayerView(controller) before starting ad-supported media.
await controller.play(Media(url: playbackUrl, imaTagUrl: adTagUrl));
```

Observe `controller.state.ima` for ad state. The events can differ by platform. To reference `IMAStatus` or `IMAEventData`, import them from `package:kvideo/gen/pigeon.g.dart`. `kvideo.dart` does not export these types.

Use the native IMA skip control if it appears. `skipIMAAd()` currently does nothing on either platform.

For playback without ads, omit `imaTagUrl`. If you do not need to initialize IMA, set `initializeIMA: false`.
