import 'dart:async';

import 'package:flutter/services.dart';

import '../models/ar_measurement_models.dart';

/// Contrat d'abstraction entre le ViewModel Flutter et le moteur AR natif
/// (ARKit + RealityKit sur iOS, ARCore sur Android).
abstract class ArEngineService {
  Stream<ArFrameState> get frameStream;

  Future<AddPointResult> addPointAtCenter();
  Future<AddPointResult> startNewLine();
  Future<AddPointResult> undoLastPoint();
  Future<void> clearAll();
  Future<void> retrySession();
  Future<void> openAppSettings();
  Future<void> setArActive(bool active);
  Future<Uint8List?> captureSnapshot();
  Future<ObjectDimensionResult> measureObjectInFrame();
  Future<void> triggerHapticFeedback();
}

/// Implémentation réelle via MethodChannel / EventChannel.
class PlatformArEngineService implements ArEngineService {
  PlatformArEngineService({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  })  : _methodChannel = methodChannel ?? const MethodChannel('sore_ar/ar_method'),
        _eventChannel = eventChannel ?? const EventChannel('sore_ar/ar_events');

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;

  Stream<ArFrameState>? _cachedStream;

  @override
  Stream<ArFrameState> get frameStream {
    _cachedStream ??= _eventChannel
        .receiveBroadcastStream()
        .where((event) => event is Map)
        .map(
          (event) => ArFrameState.fromMap(event as Map<Object?, Object?>),
        )
        .handleError((Object _) {
      // L'absence de canal sur une plateforme desktop est gérée proprement.
    });
    return _cachedStream!;
  }

  @override
  Future<AddPointResult> addPointAtCenter() async {
    try {
      final result = await _methodChannel
          .invokeMethod<Map<Object?, Object?>>('addPointAtCenter');
      return AddPointResult.fromMap(result);
    } on PlatformException {
      return const AddPointResult(placed: false, pointCount: 0, segmentCount: 0);
    } on MissingPluginException {
      return const AddPointResult(placed: false, pointCount: 0, segmentCount: 0);
    }
  }

  @override
  Future<AddPointResult> startNewLine() async {
    try {
      final result = await _methodChannel
          .invokeMethod<Map<Object?, Object?>>('startNewLine');
      return AddPointResult.fromMap(result);
    } on PlatformException {
      return const AddPointResult(placed: false, pointCount: 0, segmentCount: 0);
    } on MissingPluginException {
      return const AddPointResult(placed: false, pointCount: 0, segmentCount: 0);
    }
  }

  @override
  Future<AddPointResult> undoLastPoint() async {
    try {
      final result = await _methodChannel
          .invokeMethod<Map<Object?, Object?>>('undoLastPoint');
      return AddPointResult.fromMap(result);
    } on PlatformException {
      return const AddPointResult(placed: false, pointCount: 0, segmentCount: 0);
    } on MissingPluginException {
      return const AddPointResult(placed: false, pointCount: 0, segmentCount: 0);
    }
  }

  @override
  Future<void> clearAll() async {
    try {
      await _methodChannel.invokeMethod<void>('clearAll');
    } on PlatformException {
      // Ignoré si session non initialisée.
    } on MissingPluginException {
      // Ignoré hors plateforme mobile.
    }
  }

  @override
  Future<void> retrySession() async {
    try {
      await _methodChannel.invokeMethod<void>('retrySession');
    } on PlatformException {
      // Ignoré.
    } on MissingPluginException {
      // Ignoré.
    }
  }

  @override
  Future<void> openAppSettings() async {
    try {
      await _methodChannel.invokeMethod<void>('openAppSettings');
    } on PlatformException {
      // Ignoré.
    } on MissingPluginException {
      // Ignoré.
    }
  }

  @override
  Future<void> setArActive(bool active) async {
    try {
      await _methodChannel.invokeMethod<void>(
        'setArActive',
        <String, Object?>{'active': active},
      );
    } on PlatformException {
      // Ignoré.
    } on MissingPluginException {
      // Ignoré.
    }
  }

  @override
  Future<Uint8List?> captureSnapshot() async {
    try {
      return await _methodChannel.invokeMethod<Uint8List>('captureSnapshot');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<ObjectDimensionResult> measureObjectInFrame() async {
    try {
      final result = await _methodChannel
          .invokeMethod<Map<Object?, Object?>>('measureObjectInFrame');
      return ObjectDimensionResult.fromMap(result);
    } on PlatformException {
      return const ObjectDimensionResult(detected: false);
    } on MissingPluginException {
      return const ObjectDimensionResult(detected: false);
    }
  }

  @override
  Future<void> triggerHapticFeedback() async {
    await HapticFeedback.mediumImpact();
  }
}
