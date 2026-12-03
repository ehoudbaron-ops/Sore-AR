import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/units/measurement_unit.dart';
import '../models/ar_measurement_models.dart';
import '../services/ar_engine_service.dart';
import '../services/preferences_service.dart';

/// ViewModel MVVM pour l'écran de mesure AR.
class MeasureViewModel extends ChangeNotifier {
  MeasureViewModel({
    required this.arEngine,
    required this.preferences,
  });

  final ArEngineService arEngine;
  final PreferencesService preferences;

  StreamSubscription<ArFrameState>? _frameSubscription;

  MeasurementUnit _unit = MeasurementUnit.centimeters;
  ArFrameState _frameState = const ArFrameState.initial();
  int _pointCount = 0;
  int _segmentCount = 0;
  bool _hasActiveChain = false;
  bool _isBusy = false;
  bool _isInitialized = false;

  MeasurementUnit get unit => _unit;
  ArFrameState get frameState => _frameState;
  int get pointCount => _pointCount;
  int get segmentCount => _segmentCount;
  bool get hasAnyPoint => _pointCount > 0;
  bool get hasAnySegment => _segmentCount > 0;
  bool get hasActiveChain => _hasActiveChain;
  bool get isBusy => _isBusy;

  /// Initialise les préférences mémorisées et s'abonne au flux AR natif.
  Future<void> initialize() async {
    if (_isInitialized) return;
    _isInitialized = true;

    _unit = await preferences.loadPreferredUnit();
    notifyListeners();

    _frameSubscription = arEngine.frameStream.listen((state) {
      _frameState = state;
      notifyListeners();
    });
  }

  /// Change l'unité de mesure et la mémorise localement.
  Future<void> setUnit(MeasurementUnit newUnit) async {
    if (_unit == newUnit) return;
    _unit = newUnit;
    notifyListeners();
    await preferences.savePreferredUnit(newUnit);
  }

  /// Pose un point au centre du réticule et déclenche un retour haptique si réussi.
  Future<bool> addPoint() async {
    if (_isBusy || _frameState.trackingStatus.isErrorBlocking) return false;
    _isBusy = true;
    notifyListeners();

    try {
      final result = await arEngine.addPointAtCenter();
      if (result.placed) {
        _pointCount = result.pointCount;
        _segmentCount = result.segmentCount;
        _hasActiveChain = result.activeChainActive;
        await arEngine.triggerHapticFeedback();
      }
      return result.placed;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Mesure automatiquement les dimensions d'un objet photographié.
  Future<ObjectDimensionResult> measureObjectInFrame() async {
    if (_isBusy || _frameState.trackingStatus.isErrorBlocking) {
      return const ObjectDimensionResult(detected: false);
    }
    _isBusy = true;
    notifyListeners();

    try {
      final result = await arEngine.measureObjectInFrame();
      if (result.detected) {
        await arEngine.triggerHapticFeedback();
      }
      return result;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Termine la ligne courante pour démarrer une nouvelle mesure indépendante.
  Future<void> startNewLine() async {
    if (_isBusy || !_hasActiveChain) return;
    _isBusy = true;
    notifyListeners();

    try {
      final result = await arEngine.startNewLine();
      _pointCount = result.pointCount;
      _segmentCount = result.segmentCount;
      _hasActiveChain = result.activeChainActive;
      await arEngine.triggerHapticFeedback();
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Annule le dernier point posé (et le segment associé le cas échéant).
  Future<void> undoLastPoint() async {
    if (_isBusy || !hasAnyPoint) return;
    _isBusy = true;
    notifyListeners();

    try {
      final result = await arEngine.undoLastPoint();
      _pointCount = result.pointCount;
      _segmentCount = result.segmentCount;
      _hasActiveChain = result.activeChainActive;
      await arEngine.triggerHapticFeedback();
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Efface tous les points et segments de la scène AR.
  Future<void> clearAll() async {
    if (_isBusy || !hasAnyPoint) return;
    _isBusy = true;
    notifyListeners();

    try {
      await arEngine.clearAll();
      _pointCount = 0;
      _segmentCount = 0;
      _hasActiveChain = false;
      await arEngine.triggerHapticFeedback();
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> setArActive(bool active) => arEngine.setArActive(active);

  Future<void> retrySession() => arEngine.retrySession();

  Future<void> openAppSettings() => arEngine.openAppSettings();

  Future<Uint8List?> captureSnapshot() => arEngine.captureSnapshot();

  @override
  void dispose() {
    _frameSubscription?.cancel();
    super.dispose();
  }
}
