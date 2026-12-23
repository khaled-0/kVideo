import 'dart:async';

import 'package:flutter/widgets.dart';

import 'gen/pigeon.g.dart';
import 'kvideo.dart';

final _instanceManager = PlayerInstance();

/// Rendering parameters for the Android video texture.
class VideoTextureParams {
  /// The Flutter texture ID, or `null` before an ID has been assigned.
  final int? textureId;

  /// The video dimensions, or [Size.zero] when they are not yet known.
  final Size size;

  /// How the video fits within its display area.
  final BoxFitMode fit;

  /// Creates rendering parameters for the specified texture and video size.
  VideoTextureParams({
    required this.textureId,
    required this.size,
    required this.fit,
  });

  /// Creates initial parameters with no texture and a zero video size.
  factory VideoTextureParams.nil() =>
      VideoTextureParams(textureId: null, size: Size.zero, fit: BoxFitMode.fit);

  /// Returns a copy, retaining the current value for each `null` argument.
  VideoTextureParams copyWith({int? textureId, Size? size, BoxFitMode? fit}) {
    return VideoTextureParams(
      textureId: textureId ?? this.textureId,
      size: size ?? this.size,
      fit: fit ?? this.fit,
    );
  }
}

/// Manages a native video playback session on Android or iOS.
///
/// Await [initialize] before mounting a [PlayerView]. Call [dispose] when
/// the session is no longer needed.
class PlayerController {
  /// The identifier that connects the Flutter view to its native player.
  final id = UniqueKey().toString();

  /// The rendering mode used on Android. This setting does not affect iOS.
  final AndroidViewMode androidViewMode;

  /// Creates a controller that uses texture rendering on Android by default.
  PlayerController({this.androidViewMode = AndroidViewMode.texture});

  /// Rendering parameters observed by the view in Android texture mode.
  final ValueNotifier<VideoTextureParams> textureParams = ValueNotifier(
    VideoTextureParams.nil(),
  );

  late final _api = PlayerControllerApi(messageChannelSuffix: id);

  /// Observable playback state for this session.
  late final state = PlayerState(this);

  /// Creates and configures the native player for this session.
  Future<void> initialize({PlayerConfiguration? configuration}) async {
    await _instanceManager.create(id);
    await _api.initialize(configuration);
    PlayerEventListener.setUp(state, messageChannelSuffix: id);

    if (androidViewMode == AndroidViewMode.texture) {
      final value = await _api.initAndroidTextureView();
      textureParams.value = textureParams.value.copyWith(
        textureId: value.textureId ?? -1,
        fit: value.fit,
        size: Size(
          (value.width ?? 0).toDouble(),
          (value.height ?? 0).toDouble(),
        ),
      );
    }
  }

  /// Starts playback of [media], or stops playback if [media] is `null`.
  ///
  /// Completion does not mean the first frame has rendered.
  Future<void> play(Media? media) {
    state.tracks.value = [];
    if (media == null) return _api.stop();
    return _api.play(media);
  }

  /// Seeks backward by the configured skip interval.
  Future<void> seekBack() => _api.seekBack();

  /// Seeks forward by the configured skip interval.
  Future<void> seekForward() => _api.seekForward();

  /// Seeks to [position] relative to the start of the media.
  Future<void> seekTo(Duration position) =>
      _api.seekTo(position.inMilliseconds);

  /// Pauses playback without unloading the media.
  Future<void> pause() => _api.pause();

  /// Resumes playback of the loaded media.
  Future<void> resume() => _api.resume();

  /// Requests native picture-in-picture for the current video.
  ///
  /// Android 8+ uses [aspectRatio] (width / height). iOS uses the video ratio.
  /// Enable [autoResize] on Android 8+ to follow the video ratio, using
  /// [aspectRatio] until dimensions are known.
  /// Throws [ArgumentError] outside the inclusive range 1/2.39 to 2.39.
  Future<void> enterPiPMode({
    double aspectRatio = 16 / 9,
    bool autoResize = false,
  }) async {
    if (!aspectRatio.isFinite || aspectRatio < 1 / 2.39 || aspectRatio > 2.39) {
      throw ArgumentError.value(
        aspectRatio,
        'aspectRatio',
        'Expected 1/2.39 to 2.39',
      );
    }
    await _api.enterPiPMode(aspectRatio, autoResize);
  }

  /// Requests a return from picture-in-picture to the app.
  Future<void> exitPiPMode() => _api.exitPiPMode();

  /// Queries the native player for the playback position in whole seconds.
  Future<Duration> getProgress() =>
      _api.getProgressSecond().then((s) => Duration(seconds: s));

  /// Queries the native player for the tracks of the current media.
  Future<List<TrackData>> getTracks() => _api.getTracks();

  /// Queries the current playback status from the native player.
  Future<PlaybackStatus> getPlaybackStatus() => _api.getPlaybackStatus();

  /// Queries the current playback speed multiplier from the native player.
  Future<double> getPlaybackSpeed() => _api.getPlaybackSpeed();

  /// Queries the current video fit mode from the native player.
  Future<BoxFitMode> getFit() => _api.getFit();

  /// Changes how the video fits within its display area.
  Future<void> setFit(BoxFitMode fit) {
    if (androidViewMode == AndroidViewMode.texture) {
      textureParams.value = textureParams.value.copyWith(fit: fit);
    }

    return _api.setFit(fit);
  }

  /// Passes a preferred [track] to the native player.
  ///
  /// Pass `null` to clear the video quality preference.
  Future<void> setTrackPreference(TrackData? track) {
    return _api.setTrackPreference(track);
  }

  /// Sets the speed multiplier, where `1.0` is normal playback speed.
  Future<void> setPlaybackSpeed(double speed) {
    return _api.setPlaybackSpeed(speed);
  }

  /// Releases the native player and unregisters its Dart event listener.
  Future<void> dispose() {
    _api.dispose();
    PlayerEventListener.setUp(null, messageChannelSuffix: id);
    return _instanceManager.dispose(id);
  }

  /// Requests that the player skip the current Google IMA ad.
  ///
  /// This operation is not implemented on Android or iOS.
  Future<void> skipIMAAd() => _api.skipIMAAd();

  /// Enables or disables automatic picture-in-picture on Android 12 and later.
  ///
  /// Set [autoResize] to follow the first playing video's display ratio in
  /// parent PiP. Pausing playback leaves the window at its current size.
  static void setAutoEnterPiP(bool value, {bool autoResize = false}) =>
      _instanceManager.setAutoEnterPiPMode(value, autoResize);
}
