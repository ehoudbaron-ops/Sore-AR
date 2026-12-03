import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/app_localizations.dart';
import '../../core/theme/app_theme.dart';
import '../../core/units/measurement_unit.dart';
import '../../models/ar_measurement_models.dart';

/// Calque 2D superposé à la caméra :
/// - repères circulaires sur chaque point 3D fixé,
/// - réticule central réactif,
/// - ligne en pointillés temps réel (continue même quand le point A est hors-écran),
/// - étiquettes flottantes de distance avec appui long pour copier la valeur.
class ReticleOverlay extends StatelessWidget {
  const ReticleOverlay({
    super.key,
    required this.frameState,
    required this.unit,
    required this.hasAnyPoint,
    this.onCopyValue,
  });

  final ArFrameState frameState;
  final MeasurementUnit unit;
  final bool hasAnyPoint;
  final ValueChanged<String>? onCopyValue;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isEnglish = l10n.locale.languageCode.toLowerCase() == 'en';

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final center = Offset(width / 2, height / 2);

        final lastPoint = frameState.lastPointScreenPos;
        final previewMeters = frameState.previewDistanceMeters;
        final showPreview = hasAnyPoint && previewMeters != null;

        final rawLastOffset = (showPreview && lastPoint != null)
            ? Offset(lastPoint.x * width, lastPoint.y * height)
            : null;
        final clippedStart = rawLastOffset != null
            ? _clipSegmentStartToViewport(rawLastOffset, center, width, height)
            : null;
        final isLastPointOffscreen = rawLastOffset != null &&
            (rawLastOffset.dx < 0 ||
                rawLastOffset.dx > width ||
                rawLastOffset.dy < 0 ||
                rawLastOffset.dy > height);

        final previewLabelOffset = showPreview
            ? (clippedStart != null
                ? Offset(
                    ((clippedStart.dx + center.dx) / 2)
                        .clamp(64.0, math.max(64.0, width - 64.0)),
                    ((clippedStart.dy + center.dy) / 2)
                        .clamp(96.0, math.max(96.0, height - 160.0)),
                  )
                : Offset(center.dx, math.max(96.0, center.dy - 54.0)))
            : null;

        return Stack(
          fit: StackFit.expand,
          children: [
            // Repères nets sur tous les points 3D visibles
            for (final pt in frameState.pointPositions)
              if (pt.isVisible)
                Positioned(
                  left: pt.x * width - 8,
                  top: pt.y * height - 8,
                  child: const IgnorePointer(
                    child: _AnchorPointMarker(),
                  ),
                ),

            // Ligne en pointillés entre le dernier point et le réticule central
            if (clippedStart != null)
              IgnorePointer(
                child: CustomPaint(
                  painter: _DashedPreviewPainter(
                    start: clippedStart,
                    end: center,
                    color: AppTheme.accentAmber,
                  ),
                ),
              ),

            // Indicateur de bord quand le point A est ancré hors-écran
            if (clippedStart != null && isLastPointOffscreen)
              Positioned(
                left: clippedStart.dx.clamp(10.0, math.max(10.0, width - 10.0)) - 7,
                top: clippedStart.dy.clamp(10.0, math.max(10.0, height - 10.0)) - 7,
                child: const IgnorePointer(
                  child: _OffscreenAnchorBadge(),
                ),
              ),

            // Réticule central
            IgnorePointer(
              child: Center(
                child: _CenterReticle(hasSurfaceHit: frameState.hasSurfaceHit),
              ),
            ),

            // Étiquettes flottantes des segments validés (appui long = copier)
            for (var i = 0; i < frameState.segmentLabels.length; i++)
              if (frameState.segmentLabels[i].midpoint.isVisible)
                _PositionedDistancePill(
                  position: Offset(
                    (frameState.segmentLabels[i].midpoint.x * width)
                        .clamp(56.0, math.max(56.0, width - 56.0)),
                    (frameState.segmentLabels[i].midpoint.y * height)
                        .clamp(88.0, math.max(88.0, height - 150.0)),
                  ),
                  label: unit.formatMeters(
                    frameState.segmentLabels[i].distanceMeters,
                    isEnglish: isEnglish,
                  ),
                  semanticsLabel: l10n.segmentSemantics(
                    unit.formatMeters(
                      frameState.segmentLabels[i].distanceMeters,
                      isEnglish: isEnglish,
                    ),
                    i,
                  ),
                  isPreview: false,
                  onLongPress: () => _handleCopy(
                    unit.formatMeters(
                      frameState.segmentLabels[i].distanceMeters,
                      isEnglish: isEnglish,
                    ),
                  ),
                ),

            // Étiquette flottante temps réel sur la ligne en pointillés
            if (previewLabelOffset != null && previewMeters != null)
              _PositionedDistancePill(
                position: previewLabelOffset,
                label: unit.formatMeters(previewMeters, isEnglish: isEnglish),
                semanticsLabel: l10n.previewSemantics(
                  unit.formatMeters(previewMeters, isEnglish: isEnglish),
                ),
                isPreview: true,
                onLongPress: () => _handleCopy(
                  unit.formatMeters(previewMeters, isEnglish: isEnglish),
                ),
              ),
          ],
        );
      },
    );
  }

  void _handleCopy(String formattedValue) {
    Clipboard.setData(ClipboardData(text: formattedValue));
    HapticFeedback.selectionClick();
    onCopyValue?.call(formattedValue);
  }

  Offset _clipSegmentStartToViewport(
    Offset start,
    Offset center,
    double width,
    double height,
  ) {
    if (start.dx >= 0 &&
        start.dx <= width &&
        start.dy >= 0 &&
        start.dy <= height) {
      return start;
    }

    final dx = start.dx - center.dx;
    final dy = start.dy - center.dy;
    var tMin = 1.0;

    if (dx.abs() > 1e-4) {
      final tLeft = (0.0 - center.dx) / dx;
      final tRight = (width - center.dx) / dx;
      if (tLeft > 0) tMin = math.min(tMin, tLeft);
      if (tRight > 0) tMin = math.min(tMin, tRight);
    }
    if (dy.abs() > 1e-4) {
      final tTop = (0.0 - center.dy) / dy;
      final tBottom = (height - center.dy) / dy;
      if (tTop > 0) tMin = math.min(tMin, tTop);
      if (tBottom > 0) tMin = math.min(tMin, tBottom);
    }

    return Offset(center.dx + dx * tMin, center.dy + dy * tMin);
  }
}

class _AnchorPointMarker extends StatelessWidget {
  const _AnchorPointMarker();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppTheme.accentAmber,
        border: Border.all(color: Colors.white, width: 2.2),
        boxShadow: const [
          BoxShadow(color: Colors.black54, blurRadius: 4),
        ],
      ),
    );
  }
}

class _OffscreenAnchorBadge extends StatelessWidget {
  const _OffscreenAnchorBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: AppTheme.accentAmber, width: 3),
        boxShadow: const [
          BoxShadow(color: Colors.black54, blurRadius: 4),
        ],
      ),
    );
  }
}

class _CenterReticle extends StatelessWidget {
  const _CenterReticle({required this.hasSurfaceHit});

  final bool hasSurfaceHit;

  @override
  Widget build(BuildContext context) {
    final ringColor = hasSurfaceHit
        ? AppTheme.accentAmber
        : Colors.white.withValues(alpha: 0.72);
    final size = hasSurfaceHit ? 38.0 : 48.0;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOut,
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: ringColor,
          width: hasSurfaceHit ? 2.5 : 1.75,
        ),
        color: hasSurfaceHit
            ? AppTheme.accentAmber.withValues(alpha: 0.12)
            : Colors.transparent,
      ),
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: hasSurfaceHit ? 8 : 5,
          height: hasSurfaceHit ? 8 : 5,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: hasSurfaceHit ? AppTheme.accentAmber : Colors.white,
            boxShadow: const [
              BoxShadow(
                color: Colors.black45,
                blurRadius: 4,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PositionedDistancePill extends StatelessWidget {
  const _PositionedDistancePill({
    required this.position,
    required this.label,
    required this.semanticsLabel,
    required this.isPreview,
    this.onLongPress,
  });

  final Offset position;
  final String label;
  final String semanticsLabel;
  final bool isPreview;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: position.dx - 52,
      top: position.dy - 18,
      width: 104,
      child: Center(
        child: Semantics(
          label: semanticsLabel,
          readOnly: true,
          child: GestureDetector(
            onLongPress: onLongPress,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: isPreview
                    ? AppTheme.accentAmber
                    : Colors.black.withValues(alpha: 0.78),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: isPreview
                      ? Colors.white.withValues(alpha: 0.6)
                      : Colors.white.withValues(alpha: 0.25),
                  width: 1,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black38,
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isPreview ? Colors.black : Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedPreviewPainter extends CustomPainter {
  const _DashedPreviewPainter({
    required this.start,
    required this.end,
    required this.color,
  });

  final Offset start;
  final Offset end;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final totalLength = math.sqrt(dx * dx + dy * dy);
    if (totalLength < 4) return;

    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round;

    const dashLength = 8.0;
    const gapLength = 6.0;
    final ux = dx / totalLength;
    final uy = dy / totalLength;

    var progress = 0.0;
    while (progress < totalLength) {
      final segmentEnd = math.min(progress + dashLength, totalLength);
      canvas.drawLine(
        Offset(start.dx + ux * progress, start.dy + uy * progress),
        Offset(start.dx + ux * segmentEnd, start.dy + uy * segmentEnd),
        paint,
      );
      progress += dashLength + gapLength;
    }
  }

  @override
  bool shouldRepaint(_DashedPreviewPainter oldDelegate) {
    return oldDelegate.start != start ||
        oldDelegate.end != end ||
        oldDelegate.color != color;
  }
}
