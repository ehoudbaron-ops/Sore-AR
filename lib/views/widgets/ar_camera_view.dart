import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Encapsule la vue AR native (`ARKit/RealityKit` sur iOS, `ARCore` sur Android).
/// Utilise Hybrid Composition sur Android pour éviter les crashs `GLSurfaceView`
/// liés au VirtualDisplay sous Impeller/Vulkan.
class ArCameraView extends StatelessWidget {
  const ArCameraView({super.key});

  static const String viewType = 'sore_ar/ar_view';

  @override
  Widget build(BuildContext context) {
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        return const UiKitView(
          viewType: viewType,
          creationParamsCodec: StandardMessageCodec(),
        );
      case TargetPlatform.android:
        return PlatformViewLink(
          viewType: viewType,
          surfaceFactory: (context, controller) {
            return AndroidViewSurface(
              controller: controller as AndroidViewController,
              gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
              hitTestBehavior: PlatformViewHitTestBehavior.opaque,
            );
          },
          onCreatePlatformView: (params) {
            return PlatformViewsService.initExpensiveAndroidView(
              id: params.id,
              viewType: viewType,
              layoutDirection: TextDirection.ltr,
              creationParamsCodec: const StandardMessageCodec(),
              onFocus: () {
                params.onFocusChanged(true);
              },
            )
              ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
              ..create();
          },
        );
      default:
        // Fond neutre utilisé dans les tests widget ou aperçus desktop.
        return const ColoredBox(color: Colors.black);
    }
  }
}
