# Sore/AR

Application mobile multiplateforme (**Flutter + Platform Channels**) de mesure d'objets réels en réalité augmentée, avec **ARKit + RealityKit** (LiDAR / plans) sur iOS et **ARCore + OpenGL ES 2.0** sur Android.

## Architecture (MVVM sans dépendance pub externe)
- `lib/core/` : thèmes clair/sombre (`app_theme.dart`), localisation FR/EN (`app_localizations.dart`), conversion et formatage d'unités (`measurement_unit.dart`).
- `lib/models/` : modèles AR (`ar_measurement_models.dart`) et historique (`measurement_history_item.dart`).
- `lib/services/` : canaux natifs (`ar_engine_service.dart`, `level_sensor_service.dart`, `preferences_service.dart`, `history_storage_service.dart`) et compositeur de capture annotée (`snapshot_compositor.dart`).
- `lib/viewmodels/` : `MeasureViewModel`, `LevelViewModel`, `HistoryViewModel`.
- `lib/views/` : `HomeShell`, `MeasureScreen`, `LevelScreen`, `HistoryScreen` et widgets AR (`ArCameraView`, `ReticleOverlay`, `TrackingHelpBanner`, `ArErrorOverlay`).
- `android/app/src/main/kotlin/com/sorear/sore_ar/` : moteur ARCore, rendu GLES2, capteur d'inclinaison, stockage et partage `FileProvider`.
- `ios/Runner/AR/` : moteur ARKit/RealityKit (LiDAR + fallback plans), `CMMotionManager`, `UserDefaults` et `UIActivityViewController`.

## Fonctionnalités implémentées
1. **Mesure AR point à point** : réticule central, pose de points avec retour haptique, ligne en pointillés temps réel (continue même hors écran), enchaînement de segments, bouton **Terminer la ligne** (`✓`), annuler, tout effacer, sélecteur d'unités persistant (`cm` / `m` / `po` / `pi`).
2. **Niveau à bulle** : mode *À plat* (2D) et *Tranche / Mur* (horizon rotatif), calibration relative à `0°`, passage au vert et haptique à `0,0°`.
3. **Historique, capture, copie et partage** : capture PNG annotée, liste locale, renommage, suppression, appui long pour copier, partage natif.

> *Note : les mesures AR sont des estimations (précision indicative de ± 1 à 3 cm selon l'appareil et la luminosité). Aucune donnée personnelle n'est envoyée hors de l'appareil.*

## Lancer le projet
```bash
flutter pub get
flutter analyze
flutter test
flutter run
```
- **iOS** : ouvrir `ios/Runner.xcworkspace` dans Xcode sur macOS, configurer *Signing & Capabilities*, puis exécuter sur un iPhone réel (iOS 16+ requis).
- **Android** : activer le débogage USB sur un appareil compatible ARCore (API 24+ requis).
