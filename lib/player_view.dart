import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'gen/pigeon.g.dart';
import 'player_controller.dart';

/// How [PlayerView] displays video on Android.
enum AndroidViewMode {
  /// Embeds an interactive native Android view.
  hybrid,

  /// Displays a Flutter texture without forwarding input to the native view.
  texture,
}

/// Displays video without adding playback controls.
class PlayerView extends StatelessWidget {
  /// The controller that owns the playback session displayed by this view.
  final PlayerController controller;

  /// Gestures available to the native view on iOS and in Android hybrid mode.
  final Set<Factory<OneSequenceGestureRecognizer>> gestureRecognizers;

  /// Hit testing for the native view on iOS and in Android hybrid mode.
  final PlatformViewHitTestBehavior hitTestBehavior;

  /// Creates a view for an initialized [controller].
  const PlayerView(
    this.controller, {
    super.key,
    this.gestureRecognizers = const {},
    this.hitTestBehavior = PlatformViewHitTestBehavior.opaque,
  });

  @override
  Widget build(BuildContext context) {
    const String viewType = "dev.khaled.kvideo";

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return UiKitView(
        viewType: viewType,
        creationParams: controller.id,
        layoutDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
        creationParamsCodec: PlayerControllerApi.pigeonChannelCodec,
        gestureRecognizers: gestureRecognizers,
        hitTestBehavior: hitTestBehavior,
      );
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      if (controller.androidViewMode == AndroidViewMode.texture) {
        return ValueListenableBuilder(
          valueListenable: controller.textureParams,
          builder: (_, value, _) {
            if (value.size.isEmpty) return const SizedBox();
            return FittedBox(
              fit: value.fit == BoxFitMode.fill ? BoxFit.cover : BoxFit.contain,
              child: SizedBox.fromSize(
                size: value.size,
                child: Texture(textureId: value.textureId ?? -1),
              ),
            );
          },
        );
      }

      /// AndroidView issue: https://github.com/flutter/flutter/issues/154613
      return PlatformViewLink(
        viewType: viewType,
        surfaceFactory: (context, controller) => AndroidViewSurface(
          controller: controller as AndroidViewController,
          gestureRecognizers: gestureRecognizers,
          hitTestBehavior: hitTestBehavior,
        ),
        onCreatePlatformView: (params) {
          final view = PlatformViewsService.initSurfaceAndroidView(
            id: params.id,
            viewType: viewType,
            creationParams: controller.id,
            layoutDirection:
                Directionality.maybeOf(context) ?? TextDirection.ltr,
            creationParamsCodec: PlayerControllerApi.pigeonChannelCodec,
            onFocus: () => params.onFocusChanged(true),
          );
          view.addOnPlatformViewCreatedListener(params.onPlatformViewCreated);
          view.create();
          return view;
        },
      );
    }

    throw UnimplementedError("Unsupported platform: $defaultTargetPlatform");
  }
}
