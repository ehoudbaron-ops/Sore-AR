import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sore_ar/core/units/measurement_unit.dart';
import 'package:sore_ar/main.dart';
import 'package:sore_ar/models/ar_measurement_models.dart';
import 'package:sore_ar/services/ar_engine_service.dart';
import 'package:sore_ar/services/history_storage_service.dart';
import 'package:sore_ar/services/level_sensor_service.dart';
import 'package:sore_ar/services/preferences_service.dart';
import 'package:sore_ar/viewmodels/measure_view_model.dart';

class FakeArEngineService implements ArEngineService {
  final StreamController<ArFrameState> controller =
      StreamController<ArFrameState>.broadcast();

  int pointCount = 0;
  int segmentCount = 0;
  int hapticCount = 0;
  bool nextAddSucceeds = true;
  bool activeChain = false;

  @override
  Stream<ArFrameState> get frameStream => controller.stream;

  @override
  Future<AddPointResult> addPointAtCenter() async {
    if (!nextAddSucceeds) {
      return AddPointResult(
        placed: false,
        pointCount: pointCount,
        segmentCount: segmentCount,
        activeChainActive: activeChain,
      );
    }
    pointCount += 1;
    if (activeChain) {
      segmentCount += 1;
    }
    activeChain = true;
    return AddPointResult(
      placed: true,
      pointCount: pointCount,
      segmentCount: segmentCount,
      activeChainActive: true,
      lastSegmentMeters: segmentCount > 0 ? 0.5 : null,
    );
  }

  @override
  Future<AddPointResult> startNewLine() async {
    activeChain = false;
    return AddPointResult(
      placed: false,
      pointCount: pointCount,
      segmentCount: segmentCount,
      activeChainActive: false,
    );
  }

  @override
  Future<AddPointResult> undoLastPoint() async {
    if (pointCount > 0) pointCount -= 1;
    if (segmentCount >= pointCount && segmentCount > 0) segmentCount -= 1;
    activeChain = pointCount > 0;
    return AddPointResult(
      placed: false,
      pointCount: pointCount,
      segmentCount: segmentCount,
      activeChainActive: activeChain,
    );
  }

  @override
  Future<void> clearAll() async {
    pointCount = 0;
    segmentCount = 0;
    activeChain = false;
  }

  @override
  Future<void> openAppSettings() async {}

  @override
  Future<void> retrySession() async {}

  @override
  Future<Uint8List?> captureSnapshot() async => null;

  @override
  Future<void> triggerHapticFeedback() async {
    hapticCount += 1;
  }

  Future<void> dispose() => controller.close();
}

class FakeLevelSensorService implements LevelSensorService {
  final StreamController<GravityReading> controller =
      StreamController<GravityReading>.broadcast();

  int hapticCount = 0;

  @override
  Stream<GravityReading> get gravityStream => controller.stream;

  @override
  Future<void> triggerLevelHaptic() async {
    hapticCount += 1;
  }

  Future<void> dispose() => controller.close();
}

void main() {
  group('MeasurementUnit', () {
    test('convertit et formate correctement en français et en anglais', () {
      expect(
        MeasurementUnit.centimeters.formatMeters(0.245, isEnglish: false),
        '24,5 cm',
      );
      expect(
        MeasurementUnit.meters.formatMeters(1.25, isEnglish: false),
        '1,25 m',
      );
      expect(
        MeasurementUnit.inches.formatMeters(0.254, isEnglish: false),
        '10,0 po',
      );
      expect(
        MeasurementUnit.inches.formatMeters(0.254, isEnglish: true),
        '10.0 in',
      );
      expect(
        MeasurementUnit.feet.formatMeters(1.0, isEnglish: false),
        '3,28 pi',
      );
    });
  });

  group('MeasureViewModel', () {
    test('enchaîne les points, déclenche haptique et mémorise l’unité', () async {
      final fakeAr = FakeArEngineService();
      final prefs = InMemoryPreferencesService();
      await prefs.savePreferredUnit(MeasurementUnit.meters);

      final vm = MeasureViewModel(arEngine: fakeAr, preferences: prefs);
      await vm.initialize();

      expect(vm.unit, MeasurementUnit.meters);
      expect(await vm.addPoint(), isTrue);
      expect(vm.pointCount, 1);
      expect(vm.segmentCount, 0);
      expect(fakeAr.hapticCount, 1);

      expect(await vm.addPoint(), isTrue);
      expect(vm.pointCount, 2);
      expect(vm.segmentCount, 1);
      expect(fakeAr.hapticCount, 2);

      await vm.addPoint();
      expect(vm.pointCount, 3);
      expect(vm.segmentCount, 2);

      // Nouvelle ligne : garde les 2 segments déjà mesurés sans relier le prochain point
      await vm.startNewLine();
      expect(vm.hasActiveChain, isFalse);
      expect(vm.segmentCount, 2);
      await vm.addPoint();
      expect(vm.pointCount, 4);
      expect(vm.segmentCount, 2);

      await vm.undoLastPoint();
      expect(vm.pointCount, 3);
      expect(vm.segmentCount, 2);

      await vm.clearAll();
      expect(vm.pointCount, 0);
      expect(vm.segmentCount, 0);

      await vm.setUnit(MeasurementUnit.inches);
      expect(await prefs.loadPreferredUnit(), MeasurementUnit.inches);

      vm.dispose();
      await fakeAr.dispose();
    });
  });

  group('SoreArApp Widget', () {
    setUp(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform_views, (call) async {
        return 0;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform_views, null);
    });
    testWidgets(
        'affiche la mesure continue même hors écran, le niveau et l’historique',
        (tester) async {
      final fakeAr = FakeArEngineService();
      final fakeSensors = FakeLevelSensorService();
      final prefs = InMemoryPreferencesService();
      final historyStorage = InMemoryHistoryStorageService();

      await tester.pumpWidget(
        SoreArApp(
          arEngineService: fakeAr,
          preferencesService: prefs,
          levelSensorService: fakeSensors,
          historyStorageService: historyStorage,
          locale: const Locale('fr'),
        ),
      );
      await tester.pump();

      expect(find.text('Mesurer'), findsOneWidget);
      expect(find.text('Niveau'), findsOneWidget);
      expect(find.text('Historique'), findsOneWidget);

      // Surface détectée + pose du point A
      fakeAr.controller.add(
        const ArFrameState(
          hasSurfaceHit: true,
          isUsingLidar: true,
          trackingStatus: ArTrackingStatus.tracking,
        ),
      );
      await tester.pump();

      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pump();
      expect(fakeAr.hapticCount, 1);

      // Point A hors-écran (-0.6, 0.4) -> la distance temps réel reste visible !
      fakeAr.controller.add(
        const ArFrameState(
          hasSurfaceHit: true,
          isUsingLidar: true,
          trackingStatus: ArTrackingStatus.tracking,
          previewDistanceMeters: 0.42,
          lastPointScreenPos: ScreenPoint(x: -0.6, y: 0.4, isVisible: true),
          segmentLabels: [
            SegmentLabel(
              segmentId: 'seg-1',
              distanceMeters: 1.0,
              midpoint: ScreenPoint(x: 0.6, y: 0.3, isVisible: true),
            ),
          ],
        ),
      );
      await tester.pump();

      expect(find.text('LiDAR'), findsOneWidget);
      expect(find.text('42,0 cm'), findsOneWidget);
      expect(find.text('100 cm'), findsOneWidget);

      // Passe en mètres
      await tester.tap(find.text('m'));
      await tester.pump();
      expect(find.text('0,42 m'), findsOneWidget);
      expect(find.text('1,00 m'), findsOneWidget);

      // Capture dans l'historique (toImage/toByteData s'exécute hors zone fake-async)
      await tester.runAsync(() async {
        await tester.tap(find.byIcon(Icons.camera_alt_outlined));
        await Future<void>.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();
      expect((await historyStorage.loadItems()).length, 1);

      // Onglet Niveau (À plat puis Tranche horizontale 90° -> 0,0°)
      // Laisse le SnackBar de capture se fermer avant de tester les boutons
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Niveau'));
      await tester.pump();
      fakeSensors.controller.add(
        const GravityReading(gx: 0.0, gy: 0.0, gz: 9.81),
      );
      await tester.pump();
      expect(find.text('0,0°'), findsOneWidget);
      expect(find.text('De niveau'), findsOneWidget);

      for (var i = 0; i < 10; i++) {
        fakeSensors.controller.add(
          const GravityReading(gx: 9.81, gy: 0.0, gz: 0.0),
        );
      }
      await tester.pump();
      expect(find.text('Tranche / Mur'), findsOneWidget);
      expect(find.text('0,0°'), findsOneWidget);

      // Test calibration 0° et réinitialisation
      fakeSensors.controller.add(
        const GravityReading(gx: 9.81, gy: 1.8, gz: 0.0),
      );
      await tester.pump();
      await tester.tap(find.text('Calibrer 0°'));
      await tester.pump();
      expect(find.text('0,0°'), findsOneWidget);
      await tester.tap(find.text('Réinitialiser'));
      await tester.pump();

      // Onglet Historique -> renommage et partage
      await tester.tap(find.text('Historique'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.share_outlined), findsOneWidget);

      await tester.tap(find.byIcon(Icons.share_outlined));
      await tester.pump();
      expect(historyStorage.lastSharedText, contains('1,00 m'));

      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Table salon');
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(find.text('Table salon'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      expect(find.text('Aucune mesure enregistrée'), findsOneWidget);

      await fakeAr.dispose();
      await fakeSensors.dispose();
    });

    testWidgets('affiche un écran propre si AR non supporté', (tester) async {
      final fakeAr = FakeArEngineService();
      final fakeSensors = FakeLevelSensorService();
      final prefs = InMemoryPreferencesService();
      final historyStorage = InMemoryHistoryStorageService();

      await tester.pumpWidget(
        SoreArApp(
          arEngineService: fakeAr,
          preferencesService: prefs,
          levelSensorService: fakeSensors,
          historyStorageService: historyStorage,
          locale: const Locale('fr'),
        ),
      );
      await tester.pump();

      fakeAr.controller.add(
        const ArFrameState(
          hasSurfaceHit: false,
          isUsingLidar: false,
          trackingStatus: ArTrackingStatus.unsupported,
        ),
      );
      await tester.pump();

      expect(find.text('Réalité augmentée indisponible'), findsOneWidget);
      await fakeAr.dispose();
      await fakeSensors.dispose();
    });
  });
}
