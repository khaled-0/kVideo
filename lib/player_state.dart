import 'package:flutter/widgets.dart';
import 'package:kvideo/player_controller.dart';
import 'package:kvideo/player_view.dart';

import 'gen/pigeon.g.dart';

/// Observable playback state updated by native player events.
///
/// Access it through [PlayerController.state] and listen to the relevant
/// notifier to update your UI.
class PlayerState implements PlayerEventListener {
  final PlayerController _controller;

  /// Creates the state for a controller. Use [PlayerController.state] instead.
  PlayerState(this._controller);

  /// The latest playback position, reported in whole seconds.
  final ValueNotifier<Duration> progress = ValueNotifier(Duration.zero);

  /// The latest reported media duration, initially zero.
  final ValueNotifier<Duration> duration = ValueNotifier(Duration.zero);

  /// The latest reported buffered position from the start of the media.
  final ValueNotifier<Duration> buffer = ValueNotifier(Duration.zero);

  /// The current playback error message, or `null` when no error is reported.
  final ValueNotifier<String?> error = ValueNotifier(null);

  /// The latest playback status reported by the native player.
  final ValueNotifier<PlaybackStatus> status = ValueNotifier(
    PlaybackStatus.finished,
  );

  /// The current playback speed multiplier, initially `1.0`.
  final ValueNotifier<double> speed = ValueNotifier(1.0);

  /// The media tracks reported by the native player.
  final ValueNotifier<List<TrackData>> tracks = ValueNotifier([]);

  /// The latest picture-in-picture state.
  final ValueNotifier<PiPMode> pipMode = ValueNotifier(PiPMode.closed);

  /// The latest Google IMA ad event, if any.
  final ValueNotifier<IMAEventData?> ima = ValueNotifier(null);

  @override
  void onBufferUpdate(int second) {
    buffer.value = Duration(seconds: second);
  }

  @override
  void onDurationUpdate(int second) {
    duration.value = Duration(seconds: second);
  }

  @override
  void onIMAStatusChange(IMAEventData? data) {
    ima.value = data;
  }

  @override
  void onPlaybackError(String error) {
    this.error.value = error;
  }

  @override
  void onPlaybackSpeedUpdate(double speed) {
    this.speed.value = speed;
  }

  @override
  void onPlaybackUpdate(PlaybackStatus status) {
    this.status.value = status;
    // Clear error on successful playback
    if (error.value != null && status != PlaybackStatus.error) {
      error.value = null;
    }
  }

  @override
  void onProgressUpdate(int second) {
    progress.value = Duration(seconds: second);
  }

  @override
  void onTracksLoaded(List<TrackData> tracks) {
    /// TODO Parsed Subtitles
    this.tracks.value = [...tracks];
  }

  @override
  void onVideoSizeUpdate(VideoTextureData data) {
    if (_controller.androidViewMode != AndroidViewMode.texture) return;
    _controller.textureParams.value = _controller.textureParams.value.copyWith(
      textureId: data.textureId,
      size: (data.width != null && data.height != null)
          ? Size(data.width!.toDouble(), data.height!.toDouble())
          : null,
    );
  }

  @override
  void onPiPModeChange(PiPMode mode) {
    pipMode.value = mode;
  }
}
