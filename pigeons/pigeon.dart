import 'package:pigeon/pigeon.dart';

/// Run the following to generate pigeon
/// dart run pigeon --input pigeons/pigeon.dart
/// dart format lib/gen/pigeon.g.dart

// TODO: Keep Pigeon-generated types out of the public API. Replace exported
// types such as Media and PlayerConfiguration with hand-written equivalents
// and convert them to Pigeon types at the platform boundary. Preserve existing
// public constructors where possible and document any caller-facing changes.

@ConfigurePigeon(
  PigeonOptions(
    dartPackageName: "kvideo",
    dartOut: 'lib/gen/pigeon.g.dart',
    dartOptions: DartOptions(),
    kotlinOut: 'android/src/main/kotlin/dev/khaled/kvideo/Pigeon.g.kt',
    kotlinOptions: KotlinOptions(package: "dev.khaled.kvideo"),
    swiftOut: 'ios/kVideo/Sources/kVideo/Pigeon.g.swift',
    swiftOptions: SwiftOptions(),
  ),
)
@HostApi()
abstract class PlayerInstance {
  void create(String id);

  void dispose(String id);

  /// Android Only
  void setAutoEnterPiPMode(bool value, bool autoResize);
}

enum PlaybackStatus { playing, paused, finished, error, preparing }

enum BoxFitMode { fill, fit }

enum PiPMode { parent, active, inactive, closed }

enum IMAStatus {
  adBreakReady,
  adBreakFetchError,
  adBreakEnded,
  adBreakStarted,
  adPeriodEnded,
  adPeriodStarted,
  allAdsCompleted,
  clicked,
  complete,
  cuepointsChanged,
  iconFallbackImageClosed,
  iconTapped,
  firstQuartile,
  loaded,
  log,
  midpoint,
  pause,
  resume,
  skipped,
  started,
  tapped,
  thirdQuartile,
  contentPauseRequested,
  contentResumeRequested,

  /// iOS Only
  streamLoaded,

  /// iOS Only
  streamStarted,

  /// Android only
  pauseAdReady,

  /// Android only
  skippableStateChanged,

  /// Android only
  adProgress,

  /// Android only
  adBuffering,
}

class VideoTextureData {
  int? textureId;
  int? width;
  int? height;
  BoxFitMode? fit;
}

class IMAEventData {
  IMAStatus? status;
  double? skipOffsetSecond;
  String? adTagID;
}

@HostApi()
abstract class PlayerControllerApi {
  void initialize(PlayerConfiguration? configuration);

  /// Must be called if ViewMode is texture in android. Returns textureId,width,height
  VideoTextureData initAndroidTextureView();

  void play(Media media);

  void stop();

  void pause();

  void resume();

  void seekTo(int positionMs);

  void seekForward();

  void seekBack();

  void dispose();

  void enterPiPMode(double aspectRatio, bool autoResize);

  void exitPiPMode();

  int getProgressSecond();

  List<TrackData> getTracks();

  PlaybackStatus getPlaybackStatus();

  double getPlaybackSpeed();

  void setPlaybackSpeed(double speed);

  BoxFitMode getFit();

  void setFit(BoxFitMode fit);

  bool isPlayingIMA();

  void skipIMAAd();

  void setTrackPreference(TrackData? track);
}

@FlutterApi()
abstract class PlayerEventListener {
  /// Only used for AndroidViewMode.texture
  void onVideoSizeUpdate(VideoTextureData data);

  void onDurationUpdate(int second);

  void onProgressUpdate(int second);

  void onBufferUpdate(int second);

  void onPlaybackUpdate(PlaybackStatus status);

  void onPlaybackError(String error);

  void onIMAStatusChange(IMAEventData? data);

  void onTracksLoaded(List<TrackData> tracks);

  void onPlaybackSpeedUpdate(double speed);

  void onPiPModeChange(PiPMode mode);
}

class Media {
  /// The media URL (required)
  final String url;

  /// Widevine License URL if the media is DRM protected
  final String? drmLicenseUrl;

  /// Fairplay certificate. Can be either URL or Base64 encoded certificate
  final String? drmCertificate;

  /// Where to start media from (in seconds)
  final int? startFromSecond;

  /// HTTP headers for media requests.
  final Map<String, String>? headers;

  /// IMA Ads
  final String? imaTagUrl;

  Media({
    required this.url,
    this.drmLicenseUrl,
    this.drmCertificate,
    this.startFromSecond,
    this.headers,
    this.imaTagUrl,
  });
}

class PlayerConfiguration {
  final BufferingConfig? bufferingConfig;
  final SeekConfig? seekConfig;
  final bool? initializeIMA;

  PlayerConfiguration({
    this.bufferingConfig,
    this.seekConfig,
    this.initializeIMA,
  });
}

class BufferingConfig {
  final int? minPlaybackBufferMs;
  final int? minBufferMs;
  final int? maxBufferMs;

  BufferingConfig({
    this.minBufferMs,
    this.maxBufferMs,
    this.minPlaybackBufferMs,
  });
}

class SeekConfig {
  final int? seekForwardMs;
  final int? seekBackMs;

  SeekConfig({this.seekForwardMs, this.seekBackMs});
}

enum TrackType { audio, video, subtitle, unknown }

class TrackData {
  String? id; // Unique track ID
  TrackType? type; // audio, video, subtitle, metadata
  String? language; // en, es, fr, etc.
  String? label; // Human-readable name
  int? bitrate; // Audio/video bitrate
  int? width; // Video width
  int? height; // Video height
}

/// ---------- Downloader ---------- ///

enum DownloadStatus { downloading, waiting, error, finished }

class DownloadData {
  String? id;
  int? progress;
  DownloadStatus? status;

  // The https uri of the media
  String? originUri;

  /// Playback URI for a completed download. It is not necessarily a file URL.
  String? localUri;

  String? error;
}

@HostApi()
abstract class DownloadManagerApi {
  /// Returns a download id if task is created
  String? download(Media media, String? customId);

  @async
  void remove(String id);

  @async
  void removeAll();

  /// Returns null if download not found
  @async
  DownloadData? getStatusFor(String id);

  /// Returns id's for all downloads
  @async
  List<String> getAllDownloads();
}

@FlutterApi()
abstract class DownloadEventListener {
  // TODO: Return list of Video & Audio to download from available tracks
  // Currently autoselecting the best one
  // List<TrackData> requestTrackSelection(List<TrackData> tracks);

  // Progress between 0 to 100
  void onProgress(String id, int progress);

  /// [location] is the playback URI, the same as `DownloadData.localUri`.
  void onCompletion(String id, String location);

  void onError(String id, String error);

  void onRemoved(String id);
}

@HostApi()
abstract class DRMInfoApi {
  /// Platform: android
  WidevineInfo getWidevineInfo();
}

class WidevineInfo {
  final String vendor;
  final String? version;
  final String description;
  final String algorithms;
  final String securityLevel;
  final String? maxHdcpLevel;

  WidevineInfo({
    required this.vendor,
    required this.description,
    required this.algorithms,
    required this.securityLevel,
    this.version,
    this.maxHdcpLevel,
  });
}
