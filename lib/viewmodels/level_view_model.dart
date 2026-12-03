import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../services/level_sensor_service.dart';

/// ViewModel MVVM pour le niveau à bulle :
/// - n'écoute le capteur que lorsque l'onglet Niveau est actif,
/// - filtre passe-bas lissé sur vecteur de rotation fusionné,
/// - sens physique exact (la bulle flotte vers le côté le plus haut).
class LevelViewModel extends ChangeNotifier {
  LevelViewModel({required this.sensorService});

  final LevelSensorService sensorService;

  StreamSubscription<GravityReading>? _subscription;

  double _smoothNx = 0.0;
  double _smoothNy = 0.0;
  double _smoothNz = 1.0;

  double _zeroRollOffset = 0.0;
  double _zeroPitchOffset = 0.0;
  double _zeroEdgeOffset = 0.0;

  double _rollDegrees = 0.0;
  double _pitchDegrees = 0.0;
  double _edgeAngleDegrees = 0.0;
  double _flatTiltDegrees = 0.0;

  bool _isFlatMode = true;
  bool _isLevel = false;
  bool _hasReading = false;
  bool _sensorAvailable = true;
  bool _wasLevel = false;
  bool _isActive = false;

  double get rollDegrees => _rollDegrees - _zeroRollOffset;
  double get pitchDegrees => _pitchDegrees - _zeroPitchOffset;
  double get edgeAngleDegrees => _edgeAngleDegrees - _zeroEdgeOffset;

  double get activeAngleDegrees {
    if (!_hasReading) return 0.0;
    if (_isFlatMode) {
      if (hasCustomCalibration) {
        final r = rollDegrees;
        final p = pitchDegrees;
        return math.sqrt(r * r + p * p);
      }
      return _flatTiltDegrees;
    }
    return edgeAngleDegrees;
  }

  bool get isFlatMode => _isFlatMode;
  bool get isLevel => _hasReading && _isLevel;
  bool get hasReading => _hasReading;
  bool get sensorAvailable => _sensorAvailable;
  bool get hasCustomCalibration =>
      _zeroRollOffset != 0.0 ||
      _zeroPitchOffset != 0.0 ||
      _zeroEdgeOffset != 0.0;

  /// En repère Android/iOS normalisé (+X droite, +Y haut, +Z écran) :
  /// quand le bord gauche est plus haut, gx < 0 => rollDegrees < 0 => bulle à gauche (< 0).
  /// quand le bord bas est plus haut, gy < 0 => pitchDegrees < 0 => bulle en bas (+Y canvas).
  double get bubbleOffsetX => _isFlatMode
      ? (rollDegrees / 30.0).clamp(-1.0, 1.0)
      : (edgeAngleDegrees / 30.0).clamp(-1.0, 1.0);
  double get bubbleOffsetY =>
      _isFlatMode ? (-pitchDegrees / 30.0).clamp(-1.0, 1.0) : 0.0;

  void start() {
    setActive(true);
  }

  void setActive(bool active) {
    if (_isActive == active) return;
    _isActive = active;
    if (active) {
      _subscription ??= sensorService.gravityStream.listen(
        _onReading,
        onError: (Object _) {
          _sensorAvailable = false;
          notifyListeners();
        },
      );
    } else {
      _subscription?.cancel();
      _subscription = null;
    }
  }

  void calibrateZero() {
    if (!_hasReading) return;
    if (_isFlatMode) {
      _zeroRollOffset = _rollDegrees;
      _zeroPitchOffset = _pitchDegrees;
    } else {
      _zeroEdgeOffset = _edgeAngleDegrees;
    }
    _evaluateLevel();
    notifyListeners();
  }

  void resetCalibration() {
    _zeroRollOffset = 0.0;
    _zeroPitchOffset = 0.0;
    _zeroEdgeOffset = 0.0;
    _evaluateLevel();
    notifyListeners();
  }

  void _onReading(GravityReading reading) {
    final mag = math.sqrt(
      reading.gx * reading.gx +
          reading.gy * reading.gy +
          reading.gz * reading.gz,
    );
    if (!mag.isFinite || mag < 0.01) return;

    final nx = reading.gx / mag;
    final ny = reading.gy / mag;
    final nz = reading.gz / mag;

    if (!_hasReading) {
      _smoothNx = nx;
      _smoothNy = ny;
      _smoothNz = nz;
      _hasReading = true;
    } else {
      const alpha = 0.20;
      _smoothNx += alpha * (nx - _smoothNx);
      _smoothNy += alpha * (ny - _smoothNy);
      _smoothNz += alpha * (nz - _smoothNz);
    }

    _sensorAvailable = true;

    final absZ = _smoothNz.abs();
    if (_isFlatMode && absZ < 0.64) {
      _isFlatMode = false;
    } else if (!_isFlatMode && absZ > 0.78) {
      _isFlatMode = true;
    }

    _rollDegrees = math.atan2(_smoothNx, _smoothNz) * 180.0 / math.pi;
    _pitchDegrees = math.atan2(_smoothNy, _smoothNz) * 180.0 / math.pi;
    _flatTiltDegrees =
        math.acos(_smoothNz.abs().clamp(0.0, 1.0)) * 180.0 / math.pi;

    // Écart [-45°..+45°] par rapport au bord cardinal 90° le plus proche
    final rawEdgeDeg = math.atan2(_smoothNx, _smoothNy) * 180.0 / math.pi;
    var deviation = rawEdgeDeg % 90.0;
    if (deviation > 45.0) deviation -= 90.0;
    if (deviation < -45.0) deviation += 90.0;
    _edgeAngleDegrees = deviation;

    _evaluateLevel();
    notifyListeners();
  }

  void _evaluateLevel() {
    final currentTilt = activeAngleDegrees.abs();
    _isLevel = _hasReading && currentTilt <= 0.8;

    if (_isLevel && !_wasLevel) {
      sensorService.triggerLevelHaptic();
    }
    _wasLevel = _isLevel;
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
