import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sore_ar/core/units/measurement_unit.dart';
import 'package:sore_ar/main.dart';
import 'package:sore_ar/models/ar_measurement_models.dart';
import 'package:sore_ar/models/measurement_history_item.dart';
import 'package:sore_ar/services/ar_engine_service.dart';
import 'package:sore_ar/services/history_storage_service.dart';
import 'package:sore_ar/services/level_sensor_service.dart';
import 'package:sore_ar/services/preferences_service.dart';
import 'package:sore_ar/viewmodels/level_view_model.dart';
import 'package:sore_ar/viewmodels/measure_view_model.dart';

class FakeArEngineService implements ArEngineService {
  final StreamController<ArFrameState> controller =
      StreamController<ArFrameState>.broadcast();

  int pointCount = 0;
  int segmentCount = 0;
  int hapticCount = 0;
  bool nextAddSucceeds = true;
  bool activeChain = false;
  bool arActive = true;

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
  Future<ObjectDimensionResult> measureObjectInFrame() async {
    return const ObjectDimensionResult(
      detected: true,
      left: 0.25,
      top: 0.30,
      right: 0.75,
      bottom: 0.70,
      visibleWidthMeters: 0.60,
      visibleHeightMeters: 0.50,
      widthMeters: 0.30,
      heightMeters: 0.20,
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
  Future<void> setArActive(bool active) async {
    arActive = active;
  }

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

  group('MeasureViewModel & LevelViewModel', () {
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

    test('oriente la bulle du niveau vers le côté le plus haut', () async {
      final fakeSensors = FakeLevelSensorService();
      final levelVm = LevelViewModel(sensorService: fakeSensors);
      levelVm.start();

      // Bord droit incliné vers le bas => gauche plus haut (gx < 0) => bulle à gauche (x < 0)
      fakeSensors.controller.add(
        const GravityReading(gx: -4.0, gy: 0.0, gz: 8.9),
      );
      await Future<void>.delayed(Duration.zero);

      expect(levelVm.isFlatMode, isTrue);
      expect(levelVm.bubbleOffsetX, lessThan(0));

      levelVm.dispose();
      await fakeSensors.dispose();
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
        'mesure photo objet, mesure continue hors écran, niveau et historique',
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

      // 1) Appareil photo directement à côté de '+' => mesure l'objet (30 x 20 cm)
      await tester.tap(find.byIcon(Icons.camera_alt_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Dimensions de l’objet'), findsOneWidget);
      expect(find.text('30,0 cm'), findsWidgets);
      expect(find.text('20,0 cm'), findsWidgets);

      // Redimensionnement libre : glisser le coin haut-gauche vers la droite
      final initialWidthMatches = find.text('30,0 cm').evaluate().length;
      await tester.drag(
        find.byKey(const Key('corner_tl')),
        const Offset(60, 0),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('30,0 cm').evaluate().length,
        lessThan(initialWidthMatches),
      );

      await tester.tap(find.text('Copier'));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      // 2) Mesure manuelle continue même hors écran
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

      fakeAr.controller.add(
        const ArFrameState(
          hasSurfaceHit: true,
          isUsingLidar: true,
          trackingStatus: ArTrackingStatus.tracking,
          previewDistanceMeters: 0.42,
          lastPointScreenPos: ScreenPoint(x: -0.6, y: 0.4, isVisible: true),
          pointPositions: [ScreenPoint(x: 0.2, y: 0.4, isVisible: true)],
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

      // Capture manuelle dans l'historique via le bouton Sauvegarder
      await tester.tap(find.byIcon(Icons.bookmark_add_outlined));
      await tester.pump();
      await tester.runAsync(() async {
        for (var i = 0; i < 40; i++) {
          if ((await historyStorage.loadItems()).isNotEmpty) break;
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      await tester.pumpAndSettle();
      expect((await historyStorage.loadItems()).length, 1);

      // Laisse le SnackBar se fermer avant de tester le Niveau
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      // 3) Onglet Niveau (ARCore mis en pause automatiquement)
      await tester.tap(find.text('Niveau'));
      await tester.pump();
      expect(fakeAr.arActive, isFalse);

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

      fakeSensors.controller.add(
        const GravityReading(gx: 9.81, gy: 1.8, gz: 0.0),
      );
      await tester.pump();
      await tester.tap(find.text('Calibrer 0°'));
      await tester.pump();
      expect(find.text('0,0°'), findsOneWidget);
      await tester.tap(find.text('Réinitialiser'));
      await tester.pump();

      // 4) Onglet Historique -> partage, renommage, suppression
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

    testWidgets('aperçu image historique sans overflow sur petit écran', (
      tester,
    ) async {
      final fakeAr = FakeArEngineService();
      final fakeSensors = FakeLevelSensorService();
      final prefs = InMemoryPreferencesService();
      final historyStorage = InMemoryHistoryStorageService();

      late File tallImageFile;
      await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawRect(
          const Rect.fromLTWH(0, 0, 400, 1600),
          Paint()..color = Colors.blueGrey,
        );
        final picture = recorder.endRecording();
        final image = await picture.toImage(400, 1600);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        final tmpDir = await Directory.systemTemp.createTemp('sore_ar_test_');
        tallImageFile = File('${tmpDir.path}/tall_snapshot.png');
        await tallImageFile.writeAsBytes(byteData!.buffer.asUint8List());
      });

      await historyStorage.saveItems([
        MeasurementHistoryItem(
          id: 'tall-1',
          title: 'Mesure 03/12 10:54',
          createdAt: DateTime(2026, 12, 3, 10, 54),
          segmentMeters: const [0.563, 0.308],
          imagePath: tallImageFile.path,
        ),
      ]);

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

      await tester.tap(find.text('Historique'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mesure 03/12 10:54'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Mesure 03/12 10:54'), findsWidgets);

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await tallImageFile.parent.delete(recursive: true);
      });
      await fakeAr.dispose();
      await fakeSensors.dispose();
    });
  });
}
