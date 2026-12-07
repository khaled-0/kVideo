# kVideo Lab

On an Android or iOS device, run from this directory:

```sh
flutter pub get
flutter run
```

For the smallest standalone example, use `flutter run -t lib/quick_start.dart` instead.

## Try the demos

| Demo | What to try |
| --- | --- |
| **Quick start / Player controls** | Play an HTTPS MP4, pause/resume, stop, seek, change speed and frame fit, or go fullscreen without recreating the video view. Android has separate texture and hybrid examples. |
| **Playlist & previews** | Play the two clips in order or switch early, then go back to resume. The first clip shows app-provided captions and clickable frame previews. The demo uses one controller and pauses previews when the app is hidden. |
| **Picture-in-Picture** | Play first, then tap **Enter PiP**. On compatible Android 12+ devices, enable **Auto-enter PiP** and leave with Home. The switch is scoped to this demo. The example already sets up the Android activity and the iOS audio background mode. |
| **Adaptive HLS / DASH / Encrypted HLS** | Play, then choose an audio track or a video preference from the tracks reported by the player. **Automatic video** only resets video selection, and an Android bitrate cap can remain. DASH is Android-only. Encrypted HLS uses AES-128, not DRM. |
| **Live HLS** | Play a rolling live stream without a VOD timeline. Use **Reload source** to reconnect. |
| **Widevine / FairPlay** | Open **Edit test source** to set an HTTPS manifest and license endpoint; FairPlay also takes an HTTPS or base64 certificate. Use compatible physical hardware. Public DRM fixtures are best-effort; the FairPlay preset's published certificate is expired, so supply a current test setup. |
| **IMA pre-roll** | Start the Google test tag, watch the IMA state, and use the native skip button if it appears. Edit the source and clear the tag to compare ad-free playback. |
| **Offline library** | Add clear or AES-128 HLS with an optional stable ID. Wait for **Ready to play**, restart the app, enable airplane mode, and tap **Play offline**, then **Play download**. Try individual removal or confirm **Remove all**. On Android, use a Widevine DASH/fMP4 HLS test source whose server issues persistent offline licenses. Offline FairPlay isn't supported. |

**Edit test source** shows how to pass a harmless `X-Demo-Header` and a start position for seekable media. Only use non-sensitive test URLs and header values: Android currently logs the native `Media` object. The public samples need internet access; their providers can change them. Offline transfers run in the app process, not a foreground download service.

The catalog maps to the [playback](../docs/playback.md), [streaming](../docs/streaming.md), and [offline downloads](../docs/downloads.md) guides. The Bumblebee sample and caption text are from Flutter's `video_player` example; its preview frames are distributed with the [Flutter assets license](assets/FLUTTER_ASSETS_LICENSE.txt).

Run `flutter test` for the catalog check. On a mobile device, run `flutter test integration_test/playback_test.dart -d <device-id>` for MP4 playback, or `flutter test integration_test/offline_test.dart -d <device-id>` for the clear HLS download flow. Use a physical iPhone for iOS download testing; the simulator used here returned `unsupported URL` from the native background download task. Use the manual airplane-mode steps above to verify playback without network access.
