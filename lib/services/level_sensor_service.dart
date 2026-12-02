import 'dart:async';

import 'package:flutter/services.dart';

/// Vecteur de gravité émis par les capteurs natifs (Android SensorManager / iOS CoreMotion).
class GravityReading {
  const GravityReading({
    required this.gx,
    required this.gy,
    required this.gz,
  });

  factory GravityReading.fromMap(Map<Object?, Object?> map) {
    return GravityReading(
      gx: (map['gx'] as num?)?.toDouble() ?? 0.0,
      gy: (map['gy'] as num?)?.toDouble() ?? 0.0,
      gz: (map['gz'] as num?)?.toDouble() ?? 9.81,
    );
  }

  final double gx;
  final double gy;
  final double gz;
}

abstract class LevelSensorService {
  Stream<GravityReading> get gravityStream;
  Future<void> triggerLevelHaptic();
}

class PlatformLevelSensorService implements LevelSensorService {
  PlatformLevelSensorService({EventChannel? eventChannel})
      : _eventChannel = eventChannel ?? const EventChannel('sore_ar/sensors');

  final EventChannel _eventChannel;
  Stream<GravityReading>? _cachedStream;

  @override
  Stream<GravityReading> get gravityStream {
    _cachedStream ??= _eventChannel
        .receiveBroadcastStream()
        .where((event) => event is Map)
        .map((event) => GravityReading.fromMap(event as Map<Object?, Object?>));
    return _cachedStream!;
  }

  @override
  Future<void> triggerLevelHaptic() async {
    await HapticFeedback.selectionClick();
  }
}
