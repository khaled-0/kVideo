# kVideo

kVideo is a Flutter video playback plugin for Android and iOS. It uses Media3 / ExoPlayer on Android and AVPlayer on iOS. `PlayerView` renders the video. Your Flutter app defines the controls, fullscreen layout, and when playback starts or pauses.

[Playback guide](docs/playback.md) · [Streaming, DRM & ads](docs/streaming.md) · [Offline downloads](docs/downloads.md) · [Runnable example](example/README.md) · [Dart API reference](https://pub.dev/documentation/kvideo/latest/)

## Quick start

```sh
flutter pub add kvideo
```

- **Android:** Set `minSdk` to at least `24`.
- **iOS:** Set the Runner deployment target to at least `15.0`. If `ios/Podfile` specifies a platform version, use the same version as the Runner target.

Rebuild the app after you add the plugin. Hot reload does not register native plugins.

1. Create one controller in your screen's `State`, not in `build`.
2. Wait for `initialize()` to complete before you mount `PlayerView`.
3. Call `play()` after you mount `PlayerView`.
4. Dispose the controller when the screen no longer owns playback.

```dart
import 'package:flutter/widgets.dart';
import 'package:kvideo/kvideo.dart';

// Once per playback session, before mounting the view:
final controller = PlayerController();
await controller.initialize(
  configuration: PlayerConfiguration(initializeIMA: false),
);

// In your widget tree:
final video = AspectRatio(aspectRatio: 16 / 9, child: PlayerView(controller));

// E.g. in a Play button handler once the view is mounted:
await controller.play(Media(
  url: 'https://storage.googleapis.com/gvabox/media/samples/stock.mp4',
));
```

`play()` starts playback. It does not wait for the first frame. Observe `controller.state.status` for playback status and `controller.state.error` for playback errors. The [complete quick start](example/lib/quick_start.dart) shows how to initialize, control, and dispose the player and how to display errors.

## Platform support

| Feature | Android | iOS |
| --- | --- | --- |
| Minimum OS | API 24 (Android 7.0) | iOS 15.0 |
| Common network sources | HLS, DASH, progressive MP4 | HLS, progressive MP4 (no DASH) |
| Audio and video preferences | Media3 track selector | AVPlayer media selection and quality limits |
| DRM | Widevine (texture mode requests L3) | FairPlay |
| Google IMA ads | Use hybrid rendering for the native ad overlay | Native ad overlay |
| Picture-in-Picture | Manual or automatic when the user leaves the app (compatible devices) | Manual (compatible devices) |
| Offline playback | Media3 cache (use the returned `kvideo-download` URI) | Downloaded HLS asset (use the returned local URI) |

Video and audio codec support depend on the OS and device. kVideo does not support web or desktop. See the feature guides for platform setup and limitations.

## Run the example

Select an Android or iOS target. Run these commands from the root of the clone:

```sh
cd example
flutter pub get
flutter run
```

See the [demo catalog guide](example/README.md) for the feature walkthroughs. For a minimal player, run `flutter run -t lib/quick_start.dart` instead.

## License

[GPL-3.0](LICENSE)
