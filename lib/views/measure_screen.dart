import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n/app_localizations.dart';
import '../core/theme/app_theme.dart';
import '../core/units/measurement_unit.dart';
import '../viewmodels/history_view_model.dart';
import '../viewmodels/measure_view_model.dart';
import 'widgets/ar_camera_view.dart';
import 'widgets/reticle_overlay.dart';
import 'widgets/tracking_banner.dart';

/// Écran principal de mesure AR en plein écran caméra.
class MeasureScreen extends StatelessWidget {
  const MeasureScreen({
    super.key,
    required this.viewModel,
    required this.historyViewModel,
  });

  final MeasureViewModel viewModel;
  final HistoryViewModel historyViewModel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isEnglish = l10n.locale.languageCode.toLowerCase() == 'en';

    return AnimatedBuilder(
      animation: viewModel,
      builder: (context, _) {
        final frameState = viewModel.frameState;

        if (frameState.trackingStatus.isErrorBlocking) {
          return ArErrorOverlay(
            status: frameState.trackingStatus,
            onOpenSettings: viewModel.openAppSettings,
            onRetry: viewModel.retrySession,
          );
        }

        final arReady = frameState.hasSurfaceHit;

        return Stack(
          fit: StackFit.expand,
          children: [
            const ArCameraView(),

            ReticleOverlay(
              frameState: frameState,
              unit: viewModel.unit,
              hasAnyPoint: viewModel.hasActiveChain,
              onCopyValue: (copied) {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(l10n.copiedValueToast(copied)),
                      duration: const Duration(seconds: 2),
                    ),
                  );
              },
            ),

            SafeArea(
              child: Column(
                children: [
                  const SizedBox(height: 8),
                  _TopHudBar(
                    unit: viewModel.unit,
                    isLidar: frameState.isUsingLidar,
                    isEnglish: isEnglish,
                    onUnitChanged: (newUnit) {
                      HapticFeedback.selectionClick();
                      viewModel.setUnit(newUnit);
                    },
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.accuracyDisclaimer,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      shadows: const [
                        Shadow(color: Colors.black54, blurRadius: 4),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  TrackingHelpBanner(frameState: frameState),
                  const Spacer(),
                  _BottomControlsBar(
                    canUndo: viewModel.hasAnyPoint,
                    canClear: viewModel.hasAnyPoint,
                    arReady: arReady,
                    isBusy: viewModel.isBusy,
                    canNewLine: viewModel.hasActiveChain && !viewModel.isBusy,
                    canCapture: frameState.segmentLabels.isNotEmpty,
                    onUndo: viewModel.undoLastPoint,
                    onAddPoint: () => _handleAddPoint(context, l10n),
                    onNewLine: viewModel.startNewLine,
                    onClearAll: viewModel.clearAll,
                    onCapturePressed: () =>
                        _handleCapture(context, l10n, isEnglish),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _handleAddPoint(
    BuildContext context,
    AppLocalizations l10n,
  ) async {
    if (viewModel.isBusy) return;
    final placed = await viewModel.addPoint();
    if (!placed && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.waitSurfaceHint),
            duration: const Duration(seconds: 2),
          ),
        );
    }
  }

  Future<void> _handleCapture(
    BuildContext context,
    AppLocalizations l10n,
    bool isEnglish,
  ) async {
    final segments = viewModel.frameState.segmentLabels;
    if (segments.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.historyNeedSegmentToast),
            duration: const Duration(seconds: 2),
          ),
        );
      return;
    }

    final rawPng = await viewModel.captureSnapshot();
    await historyViewModel.saveCapture(
      rawCameraPng: rawPng,
      segments: segments,
      unit: viewModel.unit,
      isEnglish: isEnglish,
      defaultTitlePrefix: l10n.historyDefaultPrefix,
    );

    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.historySavedToast),
          duration: const Duration(seconds: 2),
        ),
      );
  }
}

class _TopHudBar extends StatelessWidget {
  const _TopHudBar({
    required this.unit,
    required this.isLidar,
    required this.isEnglish,
    required this.onUnitChanged,
  });

  final MeasurementUnit unit;
  final bool isLidar;
  final bool isEnglish;
  final ValueChanged<MeasurementUnit> onUnitChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.60),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isLidar ? Icons.radar : Icons.grid_on,
                  size: 14,
                  color: isLidar ? AppTheme.accentEmerald : Colors.white70,
                ),
                const SizedBox(width: 6),
                Text(
                  isLidar ? l10n.lidarActiveBadge : l10n.planeModeBadge,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),

          Semantics(
            label: l10n.unitSelectorLabel,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: MeasurementUnit.values.map((candidate) {
                  final selected = candidate == unit;
                  final label = candidate.symbol(isEnglish: isEnglish);
                  return Semantics(
                    button: true,
                    selected: selected,
                    label: label,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onUnitChanged(candidate),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        constraints: const BoxConstraints(
                          minWidth: 38,
                          minHeight: 34,
                        ),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? AppTheme.accentAmber
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            color: selected ? Colors.black : Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(growable: false),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomControlsBar extends StatelessWidget {
  const _BottomControlsBar({
    required this.canUndo,
    required this.canClear,
    required this.arReady,
    required this.isBusy,
    required this.canNewLine,
    required this.canCapture,
    required this.onUndo,
    required this.onAddPoint,
    required this.onNewLine,
    required this.onClearAll,
    required this.onCapturePressed,
  });

  final bool canUndo;
  final bool canClear;
  final bool arReady;
  final bool isBusy;
  final bool canNewLine;
  final bool canCapture;
  final VoidCallback onUndo;
  final VoidCallback onAddPoint;
  final VoidCallback onNewLine;
  final VoidCallback onClearAll;
  final VoidCallback onCapturePressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _CircleActionButton(
            icon: Icons.undo_rounded,
            tooltip: l10n.undoTooltip,
            enabled: canUndo,
            onPressed: onUndo,
          ),
          _CircleActionButton(
            icon: Icons.delete_outline_rounded,
            tooltip: l10n.clearAllTooltip,
            enabled: canClear,
            onPressed: onClearAll,
          ),
          Semantics(
            button: true,
            enabled: !isBusy,
            label: l10n.addPointTooltip,
            child: Tooltip(
              message: l10n.addPointTooltip,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: isBusy ? null : onAddPoint,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 74,
                  height: 74,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: arReady
                        ? AppTheme.accentAmber
                        : AppTheme.accentAmber.withValues(alpha: 0.72),
                    border: Border.all(
                      color: Colors.white,
                      width: 3,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black45,
                        blurRadius: 12,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.add_rounded,
                    size: 38,
                    color: Colors.black,
                  ),
                ),
              ),
            ),
          ),
          _CircleActionButton(
            icon: Icons.check_rounded,
            tooltip: l10n.newLineTooltip,
            enabled: canNewLine,
            onPressed: onNewLine,
          ),
          _CircleActionButton(
            icon: Icons.camera_alt_outlined,
            tooltip: l10n.captureTooltip,
            enabled: canCapture,
            onPressed: onCapturePressed,
          ),
        ],
      ),
    );
  }
}

class _CircleActionButton extends StatelessWidget {
  const _CircleActionButton({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: enabled,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: Colors.black.withValues(alpha: enabled ? 0.62 : 0.30),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: enabled ? onPressed : null,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(
                icon,
                size: 22,
                color: enabled ? Colors.white : Colors.white38,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
