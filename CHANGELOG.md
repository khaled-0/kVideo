## 0.1.3

* Fixed iOS FairPlay streaming to send `Media.headers` with certificate and license requests and reject empty or unsuccessful HTTP responses.
* Added `autoResize: true` to `enterPiPMode()` and `setAutoEnterPiP()` on Android so the PiP window can follow the video's aspect ratio.

## 0.1.2

* Fixed Android playback status reporting during transient audio focus loss, such as incoming calls. The player now reports paused while playback is suppressed.

## 0.1.1

* Added `PlayerController.exitPiPMode()` on Android and iOS. Restoring the Android host activity from automatic PiP is best effort.
* Added `enterPiPMode(aspectRatio: ...)` for Android 8+ with a default of `16 / 9`. Both platforms reject non-finite ratios and values outside `1 / 2.39` to `2.39`. iOS uses the video's ratio.

* Relicensed kVideo under the MIT License.

## 0.1.0

* **Breaking:** `DownloadManagerApi.setAndroidDataSourceHeaders` was removed. Pass per-download headers in `Media.headers` instead.
* **Breaking:** For Android offline playback, pass the completed download's `localUri` (or the `onCompletion` location) unchanged to `Media.url`. The original stream URL no longer plays from the download cache.
* Android downloads support authenticated requests and offline Widevine. Download preparation reports failures and can be canceled by removing the download.
* Fixed Android `getProgressSecond()` to return seconds instead of milliseconds.
* Revamped the example app into a feature catalog and expanded playback, Picture-in-Picture, and download documentation.

## 0.0.1

* Initial release.

## 0.0.2

* IMA Support for IOS