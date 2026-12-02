import 'package:material_ui/material_ui.dart';

import '../../core/l10n/app_localizations.dart';
import '../../models/ar_measurement_models.dart';

/// Bannière d'aide contextuelle (lumière, stabilité) pendant la détection AR.
class TrackingHelpBanner extends StatelessWidget {
  const TrackingHelpBanner({
    super.key,
    required this.frameState,
  });

  final ArFrameState frameState;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final message = _resolveMessage(l10n);
    if (message == null) return const SizedBox.shrink();

    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 20),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.16),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _resolveIcon(),
              color: Colors.amberAccent,
              size: 18,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String? _resolveMessage(AppLocalizations l10n) {
    switch (frameState.trackingStatus) {
      case ArTrackingStatus.initializing:
        return l10n.trackingInitializing;
      case ArTrackingStatus.limitedLight:
        return l10n.trackingLimitedLight;
      case ArTrackingStatus.limitedMotion:
        return l10n.trackingLimitedMotion;
      case ArTrackingStatus.limitedFeatures:
        return l10n.trackingLimitedFeatures;
      case ArTrackingStatus.tracking:
        return frameState.hasSurfaceHit ? null : l10n.moveCloserOrAimSurface;
      case ArTrackingStatus.unsupported:
      case ArTrackingStatus.permissionDenied:
        return null;
    }
  }

  IconData _resolveIcon() {
    switch (frameState.trackingStatus) {
      case ArTrackingStatus.limitedLight:
        return Icons.wb_sunny_outlined;
      case ArTrackingStatus.limitedMotion:
        return Icons.pan_tool_alt_outlined;
      case ArTrackingStatus.initializing:
      case ArTrackingStatus.limitedFeatures:
      case ArTrackingStatus.tracking:
      case ArTrackingStatus.unsupported:
      case ArTrackingStatus.permissionDenied:
        return Icons.center_focus_weak;
    }
  }
}

/// Écran d'erreur propre pour appareil incompatible ou permission caméra refusée.
class ArErrorOverlay extends StatelessWidget {
  const ArErrorOverlay({
    super.key,
    required this.status,
    required this.onOpenSettings,
    required this.onRetry,
  });

  final ArTrackingStatus status;
  final VoidCallback onOpenSettings;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isPermission = status == ArTrackingStatus.permissionDenied;
    final colorScheme = Theme.of(context).colorScheme;

    return ColoredBox(
      color: colorScheme.surface,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isPermission
                      ? Icons.no_photography_outlined
                      : Icons.view_in_ar_outlined,
                  size: 56,
                  color: colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  isPermission
                      ? l10n.permissionDeniedTitle
                      : l10n.unsupportedTitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 10),
                Text(
                  isPermission
                      ? l10n.permissionDeniedBody
                      : l10n.unsupportedBody,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                ),
                if (isPermission) ...[
                  const SizedBox(height: 22),
                  FilledButton.icon(
                    onPressed: onOpenSettings,
                    icon: const Icon(Icons.settings_outlined),
                    label: Text(l10n.openSettingsButton),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: onRetry,
                    child: Text(l10n.retryButton),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
