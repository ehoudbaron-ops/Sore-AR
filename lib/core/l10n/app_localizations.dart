import 'package:material_ui/material_ui.dart';

/// Localisation applicative sans dépendance externe (Français par défaut, Anglais prêt).
class AppLocalizations {
  AppLocalizations(this.locale);

  final Locale locale;

  static const supportedLocales = <Locale>[
    Locale('fr'),
    Locale('en'),
  ];

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations) ??
        AppLocalizations(const Locale('fr'));
  }

  bool get _isEnglish => locale.languageCode.toLowerCase() == 'en';

  String get appTitle => 'Sore/AR';

  // Onglets
  String get tabMeasure => _isEnglish ? 'Measure' : 'Mesurer';
  String get tabLevel => _isEnglish ? 'Level' : 'Niveau';
  String get tabHistory => _isEnglish ? 'History' : 'Historique';

  // Actions principales
  String get addPointTooltip =>
      _isEnglish ? 'Add measurement point' : 'Ajouter un point de mesure';
  String get undoTooltip =>
      _isEnglish ? 'Undo last point' : 'Annuler le dernier point';
  String get clearAllTooltip =>
      _isEnglish ? 'Clear all measurements' : 'Tout effacer';
  String get captureTooltip =>
      _isEnglish ? 'Capture measurement' : 'Capturer la mesure';
  String get newLineTooltip =>
      _isEnglish ? 'Finish line / Start new' : 'Terminer la ligne';
  String get unitSelectorLabel =>
      _isEnglish ? 'Measurement unit' : 'Unité de mesure';

  // États AR et messages d'aide
  String get trackingInitializing => _isEnglish
      ? 'Move your device slowly to detect surfaces'
      : 'Déplacez lentement l’appareil pour détecter les surfaces';
  String get trackingLimitedLight => _isEnglish
      ? 'Low light detected. Move to a brighter area for better accuracy.'
      : 'Lumière insuffisante. Éclairez davantage la zone pour une meilleure détection.';
  String get trackingLimitedMotion => _isEnglish
      ? 'Moving too fast. Slow down to keep surface tracking.'
      : 'Mouvement trop rapide. Ralentissez pour stabiliser le suivi.';
  String get trackingLimitedFeatures => _isEnglish
      ? 'Aim at a textured surface or edge with more visual detail.'
      : 'Visez une surface plus contrastée ou avec davantage de détails.';
  String get moveCloserOrAimSurface => _isEnglish
      ? 'Aim at a flat surface or object'
      : 'Visez une surface ou un objet';
  String get accuracyDisclaimer => _isEnglish
      ? 'Estimates (± 1 to 3 cm depending on device)'
      : 'Estimations (± 1 à 3 cm selon l’appareil)';
  String get lidarActiveBadge => 'LiDAR';
  String get planeModeBadge => _isEnglish ? 'AR Surface' : 'Plans AR';

  // Écrans d'erreur / permissions
  String get unsupportedTitle => _isEnglish
      ? 'Augmented Reality Unavailable'
      : 'Réalité augmentée indisponible';
  String get unsupportedBody => _isEnglish
      ? 'This device does not support ARKit/ARCore world tracking required by Sore/AR.'
      : 'Cet appareil ne prend pas en charge le suivi ARKit/ARCore requis par Sore/AR.';
  String get permissionDeniedTitle => _isEnglish
      ? 'Camera Access Required'
      : 'Accès à la caméra requis';
  String get permissionDeniedBody => _isEnglish
      ? 'Sore/AR needs camera access to measure real-world objects in augmented reality. All processing stays on your device.'
      : 'Sore/AR utilise la caméra pour mesurer des objets réels en réalité augmentée. Aucune donnée ne quitte votre appareil.';
  String get openSettingsButton =>
      _isEnglish ? 'Open Settings' : 'Ouvrir les réglages';
  String get retryButton => _isEnglish ? 'Retry' : 'Réessayer';

  // Niveau à bulle
  String get levelFlatMode => _isEnglish ? 'Flat surface' : 'À plat';
  String get levelEdgeMode => _isEnglish ? 'Vertical / Edge' : 'Tranche / Mur';
  String get levelAligned => _isEnglish ? 'Level' : 'De niveau';
  String get levelSensorUnavailable => _isEnglish
      ? 'Tilt sensor unavailable on this device.'
      : 'Capteur d’inclinaison indisponible sur cet appareil.';
  String get levelHoldRelative => _isEnglish
      ? 'Place your device on a surface or against an edge.'
      : 'Posez l’appareil sur une surface ou contre un bord.';
  String get levelCalibrateButton =>
      _isEnglish ? 'Set zero' : 'Calibrer 0°';
  String get levelResetButton =>
      _isEnglish ? 'Reset' : 'Réinitialiser';
  String get waitSurfaceHint => _isEnglish
      ? 'Move your phone slightly so AR finishes initializing.'
      : 'Déplacez légèrement le téléphone pour finaliser la détection AR.';
  String get photoMeasureTooltip => _isEnglish
      ? 'Snap object to measure dimensions'
      : 'Photographier un objet pour le mesurer';
  String get detectedObjectTitle =>
      _isEnglish ? 'Detected Object Dimensions' : 'Dimensions de l’objet';
  String get widthLabel => _isEnglish ? 'Width' : 'Largeur';
  String get heightLabel => _isEnglish ? 'Height' : 'Hauteur';
  String get diagonalLabel => _isEnglish ? 'Diagonal' : 'Diagonale';
  String get copyDimensionsButton =>
      _isEnglish ? 'Copy' : 'Copier';
  String get saveToHistoryButton =>
      _isEnglish ? 'Save' : 'Enregistrer';
  String get noObjectDetectedToast => _isEnglish
      ? 'Aim closely at the object and move slowly before snapping.'
      : 'Cadrez bien l’objet et bougez légèrement avant la photo.';

  // Historique, capture, copie et partage
  String get historyEmptyTitle => _isEnglish
      ? 'No saved measurements'
      : 'Aucune mesure enregistrée';
  String get historyEmptyBody => _isEnglish
      ? 'Measure an object and tap the camera button to save a snapshot here.'
      : 'Mesurez un objet puis touchez le bouton caméra pour enregistrer une capture ici.';
  String get historySavedToast => _isEnglish
      ? 'Measurement saved to History'
      : 'Mesure enregistrée dans l’historique';
  String get historyNeedSegmentToast => _isEnglish
      ? 'Place at least two points before capturing.'
      : 'Placez au moins deux points avant de capturer.';
  String get historyDefaultPrefix => _isEnglish ? 'Measurement' : 'Mesure';
  String get renameTitle => _isEnglish ? 'Rename measurement' : 'Renommer la mesure';
  String get renameHint => _isEnglish ? 'Name (e.g. Desk width)' : 'Nom (ex. Largeur bureau)';
  String get cancelButton => _isEnglish ? 'Cancel' : 'Annuler';
  String get saveButton => _isEnglish ? 'Save' : 'Enregistrer';
  String get deleteButton => _isEnglish ? 'Delete' : 'Supprimer';
  String get renameTooltip => _isEnglish ? 'Rename' : 'Renommer';
  String get shareTooltip => _isEnglish ? 'Share' : 'Partager';
  String get deleteTooltip => _isEnglish ? 'Delete' : 'Supprimer';
  String get totalLabel => _isEnglish ? 'Total' : 'Total';
  String copiedValueToast(String value) =>
      _isEnglish ? 'Copied: $value' : 'Copié : $value';

  // Accessibilité
  String segmentSemantics(String formattedValue, int index) {
    return _isEnglish
        ? 'Segment ${index + 1}: $formattedValue'
        : 'Segment ${index + 1} : $formattedValue';
  }

  String previewSemantics(String formattedValue) {
    return _isEnglish
        ? 'Current live distance: $formattedValue'
        : 'Distance en cours : $formattedValue';
  }
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      AppLocalizations.supportedLocales.any(
        (supported) => supported.languageCode == locale.languageCode,
      );

  @override
  Future<AppLocalizations> load(Locale locale) async =>
      AppLocalizations(locale);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}
