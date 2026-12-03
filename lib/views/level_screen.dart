import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/l10n/app_localizations.dart';
import '../core/theme/app_theme.dart';
import '../viewmodels/level_view_model.dart';

/// Écran Niveau à bulle utilisant le vecteur de rotation matériel.
class LevelScreen extends StatelessWidget {
  const LevelScreen({
    super.key,
    required this.viewModel,
  });

  final LevelViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isEnglish = l10n.locale.languageCode.toLowerCase() == 'en';
    final colorScheme = Theme.of(context).colorScheme;

    return AnimatedBuilder(
      animation: viewModel,
      builder: (context, _) {
        if (!viewModel.sensorAvailable) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.sensors_off_rounded,
                      size: 52, color: colorScheme.primary),
                  const SizedBox(height: 14),
                  Text(
                    l10n.levelSensorUnavailable,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ],
              ),
            ),
          );
        }

        final isLevel = viewModel.isLevel;
        final accent = isLevel ? AppTheme.accentEmerald : AppTheme.accentAmber;
        final formattedAngle = viewModel.hasReading
            ? _formatDegrees(viewModel.activeAngleDegrees, isEnglish: isEnglish)
            : '--,-°';

        return ColoredBox(
          color: isLevel
              ? AppTheme.accentEmerald.withValues(alpha: 0.16)
              : colorScheme.surface,
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final dialSize =
                    (constraints.maxHeight * 0.38).clamp(180.0, 270.0);
                return SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: IntrinsicHeight(
                      child: Column(
                        children: [
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              viewModel.isFlatMode
                                  ? l10n.levelFlatMode
                                  : l10n.levelEdgeMode,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelLarge
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          const Spacer(),
                          SizedBox(
                            width: dialSize,
                            height: dialSize,
                            child: CustomPaint(
                              painter: _SpiritLevelPainter(
                                bubbleX: viewModel.bubbleOffsetX,
                                bubbleY: viewModel.bubbleOffsetY,
                                edgeAngleDegrees: viewModel.edgeAngleDegrees,
                                isFlatMode: viewModel.isFlatMode,
                                isLevel: isLevel,
                                accentColor: accent,
                                outlineColor: colorScheme.outlineVariant,
                                surfaceColor:
                                    colorScheme.surfaceContainerHighest,
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),
                          Semantics(
                            liveRegion: true,
                            label:
                                '$formattedAngle ${isLevel ? l10n.levelAligned : ""}',
                            child: Column(
                              children: [
                                Text(
                                  formattedAngle,
                                  style: Theme.of(context)
                                      .textTheme
                                      .displayMedium
                                      ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: isLevel
                                            ? AppTheme.accentEmerald
                                            : colorScheme.onSurface,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  isLevel
                                      ? l10n.levelAligned
                                      : l10n.levelHoldRelative,
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyMedium
                                      ?.copyWith(
                                        color: isLevel
                                            ? AppTheme.accentEmerald
                                            : colorScheme.onSurfaceVariant,
                                        fontWeight: isLevel
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 24),
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 12,
                              runSpacing: 8,
                              children: [
                                FilledButton.tonalIcon(
                                  onPressed: viewModel.hasReading
                                      ? viewModel.calibrateZero
                                      : null,
                                  icon:
                                      const Icon(Icons.exposure_zero_rounded),
                                  label: Text(l10n.levelCalibrateButton),
                                ),
                                if (viewModel.hasCustomCalibration)
                                  OutlinedButton.icon(
                                    onPressed: viewModel.resetCalibration,
                                    icon: const Icon(Icons.refresh_rounded),
                                    label: Text(l10n.levelResetButton),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  String _formatDegrees(double deg, {required bool isEnglish}) {
    final rounded = deg.abs() < 0.05 ? 0.0 : deg;
    final raw = '${rounded.toStringAsFixed(1)}°';
    return isEnglish ? raw : raw.replaceAll('.', ',');
  }
}

class _SpiritLevelPainter extends CustomPainter {
  const _SpiritLevelPainter({
    required this.bubbleX,
    required this.bubbleY,
    required this.edgeAngleDegrees,
    required this.isFlatMode,
    required this.isLevel,
    required this.accentColor,
    required this.outlineColor,
    required this.surfaceColor,
  });

  final double bubbleX;
  final double bubbleY;
  final double edgeAngleDegrees;
  final bool isFlatMode;
  final bool isLevel;
  final Color accentColor;
  final Color outlineColor;
  final Color surfaceColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 8;

    if (!isFlatMode) {
      // Mode Tranche / Mur : l'horizon suit fidèlement l'horizontale physique
      canvas.save();
      final clipPath = Path()
        ..addOval(Rect.fromCircle(center: center, radius: radius));
      canvas.clipPath(clipPath);

      canvas.drawCircle(center, radius, Paint()..color = surfaceColor);

      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(edgeAngleDegrees * math.pi / 180.0);
      canvas.drawRect(
        Rect.fromLTRB(-radius * 1.5, 0, radius * 1.5, radius * 1.5),
        Paint()..color = accentColor.withValues(alpha: isLevel ? 0.85 : 0.65),
      );
      canvas.drawLine(
        Offset(-radius, 0),
        Offset(radius, 0),
        Paint()
          ..color = Colors.white
          ..strokeWidth = 2.5,
      );
      canvas.restore();
      canvas.restore();

      final tickPaint = Paint()
        ..color = Colors.white
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(center.dx - radius - 4, center.dy),
        Offset(center.dx - radius + 20, center.dy),
        tickPaint,
      );
      canvas.drawLine(
        Offset(center.dx + radius - 20, center.dy),
        Offset(center.dx + radius + 4, center.dy),
        tickPaint,
      );

      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = isLevel ? accentColor : outlineColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = isLevel ? 4.0 : 2.5,
      );
      return;
    }

    canvas.drawCircle(
      center,
      radius,
      Paint()..color = surfaceColor.withValues(alpha: 0.45),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = isLevel ? accentColor : outlineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = isLevel ? 4.0 : 2.5,
    );

    final crossPaint = Paint()
      ..color = outlineColor.withValues(alpha: 0.7)
      ..strokeWidth = 1.5;
    canvas.drawLine(
      Offset(center.dx - radius, center.dy),
      Offset(center.dx + radius, center.dy),
      crossPaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - radius),
      Offset(center.dx, center.dy + radius),
      crossPaint,
    );

    canvas.drawCircle(
      center,
      36,
      Paint()
        ..color = accentColor.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    final maxTravel = radius - 38;
    final bx = center.dx + bubbleX * maxTravel;
    final by = center.dy + bubbleY * maxTravel;
    final bubbleOffset = Offset(bx, by);

    canvas.drawCircle(
      bubbleOffset,
      34,
      Paint()..color = accentColor.withValues(alpha: isLevel ? 0.95 : 0.80),
    );
    canvas.drawCircle(
      Offset(bx - 9, by - 9),
      8,
      Paint()..color = Colors.white.withValues(alpha: 0.50),
    );
  }

  @override
  bool shouldRepaint(_SpiritLevelPainter oldDelegate) {
    return oldDelegate.bubbleX != bubbleX ||
        oldDelegate.bubbleY != bubbleY ||
        oldDelegate.edgeAngleDegrees != edgeAngleDegrees ||
        oldDelegate.isFlatMode != isFlatMode ||
        oldDelegate.isLevel != isLevel ||
        oldDelegate.accentColor != accentColor;
  }
}
