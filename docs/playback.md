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

Call `await controller.exitPiPMode()` to request a return to the app on Android or iOS. When the Android host activity entered PiP automatically (`PiPMode.parent`), restoration is best effort.

For manual entry, `await controller.enterPiPMode(aspectRatio: 4 / 3)` requests a width-to-height ratio on Android 8+. The default is `16 / 9`. Non-finite values and ratios outside `1 / 2.39` through `2.39` throw `ArgumentError` on both platforms. iOS uses the video's ratio, and older Android versions use the system default.

On Android 8+, `await controller.enterPiPMode(autoResize: true)` follows the video's display ratio as it changes. The window uses `aspectRatio` until dimensions are available and keeps the last valid ratio during interruptions. Call `enterPiPMode(aspectRatio: 4 / 3)` again to switch back to a fixed ratio without leaving PiP. This option does not affect automatic entry for the host activity or iOS.

> **MIUI 13 (Android 12):** Ratio changes may not take effect until the user touches the PiP window.

### Android: browse the app while PiP plays

kVideo opens its native `PiPActivity` in a separate Android task. The PiP activity uses the same Media3 player without restarting playback. The Flutter activity stays full size and can show other routes while the PiP window plays video.

1. Check that the device supports PiP.
2. If the Flutter activity uses automatic PiP, disable it before you open the dedicated PiP activity.
3. Call `await controller.enterPiPMode()` during playback.

Keep the controller alive when the fullscreen route closes. For example, let an app-level playback session own the controller. Use these events to manage the app routes and playback:

- `PiPMode.active`: Return to the browsing route.
- `PiPMode.inactive`: Restore the player route if necessary.
- `PiPMode.closed`: Decide whether to pause or stop playback.

### Android: enter PiP when the user leaves the app

In this mode, the Flutter activity enters PiP. kVideo does not open the dedicated PiP activity. On Android 12 and later:

1. Set `android:supportsPictureInPicture="true"` on the host Flutter activity.
2. Call `PlayerController.setAutoEnterPiP(true)` when the playback flow starts.
3. Call `PlayerController.setAutoEnterPiP(false)` when that flow ends.

Use `PlayerController.setAutoEnterPiP(true, autoResize: true)` to follow the first playing video's display ratio. If no video is playing, the window keeps its size. The flag defaults to `false` and does not control whether the app enters PiP.

This setting applies to the entire app. kVideo reports `PiPMode.parent` when the Flutter activity enters PiP. Close any dialogs that the PiP window does not need. Hide any playback controls that the PiP window does not need.

### iOS: automatic entry from fullscreen

iOS can start PiP automatically during [eligible fullscreen playback](https://developer.apple.com/library/archive/documentation/WindowsViews/Conceptual/AdoptingMultitaskingOniPad/QuickStartForPictureInPicture.html) if the device and system settings allow it.

1. In the Runner target, enable **Audio, AirPlay, and Picture in Picture** under **Background Modes**.
2. Mount `PlayerView` so it fills the app window.
3. Start playback before the user leaves the app.

To start PiP manually, call `await controller.enterPiPMode()` while the mounted view plays video. `setAutoEnterPiP` does not change PiP behavior on iOS. kVideo does not enable automatic PiP for an inline view.

### App lifecycle

Observe `controller.state.pipMode`. To reference `PiPMode` by name, import `package:kvideo/gen/pigeon.g.dart` with `show PiPMode`. `kvideo.dart` does not export it.

If Flutter becomes hidden during `PiPMode.active` or `PiPMode.parent`, continue playback. Do not dispose the controller in response to that event.

## Production patterns

- **Full episodes and live channels:** Get a fresh playback URL, check the user's access, and resolve request headers before you create `Media`. Keep retry, next-episode, and live controls in the app. If the user switches items before you receive a URL, discard the result for the previous item.
- **Trailers and short-form video:** Let the route or feed own playback. Pause when the player leaves the visible area. Reuse a controller when you play items in sequence. Do not initialize a native decoder for each off-screen item.
- **Subtitles and thumbnail previews:** Implement these features in the app. The API defines `TrackType.subtitle`, but the plugin does not provide a working subtitle selector or a preview UI.
