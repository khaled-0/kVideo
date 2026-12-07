/// Native video playback for Flutter apps on Android and iOS.
///
/// Use [PlayerController] to manage playback and [PlayerView] to display video.
library;

import 'player_controller.dart';
import 'player_view.dart';

export 'gen/pigeon.g.dart'
    show
        Media,
        BoxFitMode,
        PlayerConfiguration,
        PlaybackStatus,
        TrackData,
        TrackType,
        SeekConfig,
        BufferingConfig,
        DownloadEventListener,
        DownloadManagerApi,
        DownloadData,
        DownloadStatus;
export 'player_controller.dart';
export 'player_state.dart';
export 'player_view.dart';
