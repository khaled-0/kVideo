# Playback and custom controls

[Home](../README.md) · [Streaming, DRM & ads](streaming.md) · [Downloads](downloads.md)

## Own the controller for the playback session

1. Create one `PlayerController` for the session.
2. Wait for `initialize()` to complete before you use the controller.
3. Give `PlayerView(controller)` a bounded size. For example, place it inside an `AspectRatio`.
4. Call `play(Media(url: ...))` to start or replace media.
5. Dispose the controller when the session ends.

Use `pause()` and `resume()` to control the current item. `play(null)` calls the native stop operation. On iOS, this operation pauses playback and retains the current item.

Only the owner of a controller should dispose it. A route, mini-player, or fullscreen view can use the controller without owning it. Prefer to move the view rather than mount two native views for the same controller.

The [quick start](../example/lib/quick_start.dart) shows how a screen owns its controller.

### Android rendering modes

- **`AndroidViewMode.texture` (default):** renders a Flutter `Texture`. Put controls and gesture handlers in Flutter. The view stays empty until the native player reports video dimensions.
- **`AndroidViewMode.hybrid`:** embeds the native Android view. Use it for a native ad overlay or when testing streams that require a higher Widevine security level than L3.

Select the mode when you create the controller with `PlayerController(androidViewMode: ...)`. On iOS, `PlayerView` always uses `UiKitView`.

`BoxFitMode.fit` keeps the entire frame visible. `BoxFitMode.fill` fills the view and crops the frame if necessary.

## Build controls from player state

`controller.state` exposes `ValueNotifier`s for `status`, `error`, `progress`, `duration`, `buffer`, `speed`, `tracks`, `pipMode`, and `ima`. Use `ValueListenableBuilder` to rebuild only the widgets that need each value. Use `addListener` for actions that do not rebuild widgets. Remove the listener when you dispose its owner.

```dart
ValueListenableBuilder<Duration>(
  valueListenable: controller.state.progress,
  builder: (context, position, child) => Text('${position.inSeconds} s'),
)
```

Progress events report whole seconds. `seekTo(Duration)` sends milliseconds. Use the `progress` notifier for a timeline on both platforms. On Android, `getProgress()` reads a native value in milliseconds and interprets it as seconds.

Enable seek controls only when the source supports seeking and has a usable duration. Buffer values differ by platform. Do not interpret them as the same buffering percentage on both platforms.

Catch errors from controller calls such as `initialize()`. Observe `state.error` for errors that the native player reports later. The `play()` future can complete before the media is ready.

To start the next item automatically, wait for a `finished` event for an active queue item. Ignore the initial `finished` value before playback starts. Reset the app's timeline when you switch items. Do not assume that switching items clears all notifiers.

## Picture-in-Picture (PiP)

### Android

Check device support before you offer PiP. For manual entry, call `await controller.enterPiPMode()` during playback. This opens the plugin's PiP activity.

For automatic entry when the user leaves the app, follow the Dart API guidance for Android 12 and later:

1. Set `android:supportsPictureInPicture="true"` on the host Flutter activity.
2. Call `PlayerController.setAutoEnterPiP(true)`.
3. Disable automatic entry when the playback flow that enabled it ends.

`setAutoEnterPiP` applies to the entire app.

### iOS

In the Runner target, enable **Audio, AirPlay, and Picture in Picture** under **Background Modes**. Call `await controller.enterPiPMode()` when the view is mounted and the video is playing. `setAutoEnterPiP` does nothing on iOS.

### App lifecycle

To reference `PiPMode` by name, import `package:kvideo/gen/pigeon.g.dart` with `show PiPMode`. `kvideo.dart` does not export it.

Do not pause only because the app becomes hidden while PiP is active. The same rule applies when the Android host activity reports `PiPMode.parent`.

## Production patterns

- **Full episodes and live channels:** Get a fresh playback URL, check the user's access, and resolve request headers before you create `Media`. Keep retry, next-episode, and live controls in the app. If the user switches items before you receive a URL, discard the result for the previous item.
- **Trailers and short-form video:** Let the route or feed own playback. Pause when the player leaves the visible area. Reuse a controller when you play items in sequence. Do not initialize a native decoder for each off-screen item.
- **Subtitles and thumbnail previews:** Implement these features in the app. The API defines `TrackType.subtitle`, but the plugin does not provide a working subtitle selector or a preview UI.
