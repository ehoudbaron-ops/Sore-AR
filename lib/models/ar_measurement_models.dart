/// État du suivi AR remonté par la couche native (ARKit / ARCore).
enum ArTrackingStatus {
  initializing,
  tracking,
  limitedLight,
  limitedMotion,
  limitedFeatures,
  unsupported,
  permissionDenied;

  static ArTrackingStatus fromWire(String? value) {
    switch (value) {
      case 'tracking':
        return ArTrackingStatus.tracking;
      case 'limited_light':
        return ArTrackingStatus.limitedLight;
      case 'limited_motion':
        return ArTrackingStatus.limitedMotion;
      case 'limited_features':
        return ArTrackingStatus.limitedFeatures;
      case 'unsupported':
        return ArTrackingStatus.unsupported;
      case 'permission_denied':
        return ArTrackingStatus.permissionDenied;
      case 'initializing':
      default:
        return ArTrackingStatus.initializing;
    }
  }

  bool get isErrorBlocking =>
      this == ArTrackingStatus.unsupported ||
      this == ArTrackingStatus.permissionDenied;
}

/// Position normalisée [0.0 .. 1.0] projetée sur la vue AR (indépendante du DPI).
class ScreenPoint {
  const ScreenPoint({
    required this.x,
    required this.y,
    this.isVisible = true,
  });

  factory ScreenPoint.fromMap(Map<Object?, Object?> map) {
    return ScreenPoint(
      x: (map['x'] as num?)?.toDouble() ?? 0.5,
      y: (map['y'] as num?)?.toDouble() ?? 0.5,
      isVisible: (map['isVisible'] as bool?) ?? true,
    );
  }

  final double x;
  final double y;
  final bool isVisible;
}

/// Étiquette d'un segment validé avec son milieu projeté en coordonnées écran.
class SegmentLabel {
  const SegmentLabel({
    required this.segmentId,
    required this.distanceMeters,
    required this.midpoint,
  });

  factory SegmentLabel.fromMap(Map<Object?, Object?> map) {
    final midpointMap = map['midpoint'] as Map<Object?, Object?>?;
    return SegmentLabel(
      segmentId: (map['segmentId'] as String?) ?? '',
      distanceMeters: (map['distanceMeters'] as num?)?.toDouble() ?? 0.0,
      midpoint: midpointMap != null
          ? ScreenPoint.fromMap(midpointMap)
          : const ScreenPoint(x: 0.5, y: 0.5, isVisible: false),
    );
  }

  final String segmentId;
  final double distanceMeters;
  final ScreenPoint midpoint;
}

/// État instantané d'une frame AR diffusé par la couche native.
class ArFrameState {
  const ArFrameState({
    required this.hasSurfaceHit,
    required this.isUsingLidar,
    required this.trackingStatus,
    this.activeChainActive = false,
    this.previewDistanceMeters,
    this.lastPointScreenPos,
    this.segmentLabels = const [],
  });

  const ArFrameState.initial()
      : hasSurfaceHit = false,
        isUsingLidar = false,
        trackingStatus = ArTrackingStatus.initializing,
        activeChainActive = false,
        previewDistanceMeters = null,
        lastPointScreenPos = null,
        segmentLabels = const [];

  factory ArFrameState.fromMap(Map<Object?, Object?> map) {
    final rawLastPoint = map['lastPointScreenPos'] as Map<Object?, Object?>?;
    final rawSegments = map['segmentLabels'] as List<Object?>? ?? const [];

    return ArFrameState(
      hasSurfaceHit: (map['hasSurfaceHit'] as bool?) ?? false,
      isUsingLidar: (map['isUsingLidar'] as bool?) ?? false,
      trackingStatus: ArTrackingStatus.fromWire(
        map['trackingStatus'] as String?,
      ),
      activeChainActive: (map['activeChainActive'] as bool?) ?? false,
      previewDistanceMeters:
          (map['previewDistanceMeters'] as num?)?.toDouble(),
      lastPointScreenPos:
          rawLastPoint != null ? ScreenPoint.fromMap(rawLastPoint) : null,
      segmentLabels: rawSegments
          .whereType<Map<Object?, Object?>>()
          .map(SegmentLabel.fromMap)
          .toList(growable: false),
    );
  }

  final bool hasSurfaceHit;
  final bool isUsingLidar;
  final ArTrackingStatus trackingStatus;
  final bool activeChainActive;
  final double? previewDistanceMeters;
  final ScreenPoint? lastPointScreenPos;
  final List<SegmentLabel> segmentLabels;
}

/// Résultat retourné après la pose d'un point dans l'espace 3D.
class AddPointResult {
  const AddPointResult({
    required this.placed,
    required this.pointCount,
    required this.segmentCount,
    this.activeChainActive = false,
    this.lastSegmentMeters,
  });

  factory AddPointResult.fromMap(Map<Object?, Object?>? map) {
    if (map == null) {
      return const AddPointResult(placed: false, pointCount: 0, segmentCount: 0);
    }
    return AddPointResult(
      placed: (map['placed'] as bool?) ?? false,
      pointCount: (map['pointCount'] as int?) ?? 0,
      segmentCount: (map['segmentCount'] as int?) ?? 0,
      activeChainActive: (map['activeChainActive'] as bool?) ?? false,
      lastSegmentMeters: (map['lastSegmentMeters'] as num?)?.toDouble(),
    );
  }

  final bool placed;
  final int pointCount;
  final int segmentCount;
  final bool activeChainActive;
  final double? lastSegmentMeters;
}
