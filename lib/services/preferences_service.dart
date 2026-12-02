import 'package:flutter/services.dart';

import '../core/units/measurement_unit.dart';

/// Persistance locale des préférences sans dépendance externe
/// (SharedPreferences sur Android, UserDefaults sur iOS).
abstract class PreferencesService {
  Future<MeasurementUnit> loadPreferredUnit();
  Future<void> savePreferredUnit(MeasurementUnit unit);
}

class PlatformPreferencesService implements PreferencesService {
  PlatformPreferencesService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('sore_ar/prefs');

  final MethodChannel _channel;
  static const String _unitKey = 'preferred_measurement_unit';

  @override
  Future<MeasurementUnit> loadPreferredUnit() async {
    try {
      final raw = await _channel.invokeMethod<String>(
        'getString',
        <String, Object?>{'key': _unitKey},
      );
      return MeasurementUnit.fromId(raw);
    } on MissingPluginException {
      return MeasurementUnit.centimeters;
    } on PlatformException {
      return MeasurementUnit.centimeters;
    }
  }

  @override
  Future<void> savePreferredUnit(MeasurementUnit unit) async {
    try {
      await _channel.invokeMethod<void>(
        'setString',
        <String, Object?>{'key': _unitKey, 'value': unit.id},
      );
    } on MissingPluginException {
      // Fallback silencieux en environnement de test ou plateforme desktop.
    } on PlatformException {
      // Évite de bloquer l'UX si l'écriture locale échoue ponctuellement.
    }
  }
}

/// Implémentation en mémoire pour les tests unitaires et widget tests.
class InMemoryPreferencesService implements PreferencesService {
  MeasurementUnit _unit = MeasurementUnit.centimeters;

  @override
  Future<MeasurementUnit> loadPreferredUnit() async => _unit;

  @override
  Future<void> savePreferredUnit(MeasurementUnit unit) async {
    _unit = unit;
  }
}
