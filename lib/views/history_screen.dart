import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n/app_localizations.dart';
import '../models/measurement_history_item.dart';
import '../viewmodels/history_view_model.dart';
import '../viewmodels/measure_view_model.dart';

/// Écran Historique des mesures : prévisualisation, renommage, suppression,
/// copie par appui long et partage avec capture annotée.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({
    super.key,
    required this.historyViewModel,
    required this.measureViewModel,
  });

  final HistoryViewModel historyViewModel;
  final MeasureViewModel measureViewModel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isEnglish = l10n.locale.languageCode.toLowerCase() == 'en';
    final colorScheme = Theme.of(context).colorScheme;

    return AnimatedBuilder(
      animation: Listenable.merge([historyViewModel, measureViewModel]),
      builder: (context, _) {
        final items = historyViewModel.items;
        final unit = measureViewModel.unit;

        if (items.isEmpty) {
          return SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.history_rounded,
                      size: 56,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      l10n.historyEmptyTitle,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      l10n.historyEmptyBody,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return SafeArea(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final item = items[index];
              final summary = historyViewModel.formatSummary(
                item,
                unit,
                isEnglish: isEnglish,
              );
              final totalText =
                  unit.formatMeters(item.totalMeters, isEnglish: isEnglish);

              return _HistoryCard(
                item: item,
                summary: summary,
                totalText: totalText,
                onTapImage: () => _openImagePreview(context, item, summary),
                onLongPress: () {
                  Clipboard.setData(ClipboardData(text: totalText));
                  HapticFeedback.selectionClick();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(l10n.copiedValueToast(totalText)),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
                onRename: () => _showRenameDialog(context, item, l10n),
                onShare: () => historyViewModel.shareItem(
                  item,
                  unit,
                  isEnglish: isEnglish,
                ),
                onDelete: () => historyViewModel.deleteItem(item.id),
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _showRenameDialog(
    BuildContext context,
    MeasurementHistoryItem item,
    AppLocalizations l10n,
  ) async {
    final confirmed = await showDialog<String>(
      context: context,
      builder: (_) => _RenameMeasurementDialog(
        initialTitle: item.title,
        l10n: l10n,
      ),
    );

    if (confirmed != null && confirmed.trim().isNotEmpty) {
      await historyViewModel.renameItem(item.id, confirmed);
    }
  }

  void _openImagePreview(
    BuildContext context,
    MeasurementHistoryItem item,
    String summary,
  ) {
    final path = item.imagePath;
    if (path == null || path.startsWith('memory://')) return;
    final file = File(path);
    if (!file.existsSync()) return;

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final maxDialogHeight = MediaQuery.sizeOf(dialogContext).height * 0.85;
        return Dialog(
          insetPadding: const EdgeInsets.all(16),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: maxDialogHeight,
              minWidth: 240,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: Image.file(file, fit: BoxFit.contain),
                ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    summary,
                    textAlign: TextAlign.center,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({
    required this.item,
    required this.summary,
    required this.totalText,
    required this.onTapImage,
    required this.onLongPress,
    required this.onRename,
    required this.onShare,
    required this.onDelete,
  });

  final MeasurementHistoryItem item;
  final String summary;
  final String totalText;
  final VoidCallback onTapImage;
  final VoidCallback onLongPress;
  final VoidCallback onRename;
  final VoidCallback onShare;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final path = item.imagePath;
    final hasFileImage =
        path != null && !path.startsWith('memory://') && File(path).existsSync();

    return Semantics(
      label: '${item.title}, $summary',
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onLongPress: onLongPress,
          onTap: onTapImage,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 68,
                    height: 68,
                    child: hasFileImage
                        ? Image.file(File(path), fit: BoxFit.cover)
                        : ColoredBox(
                            color: colorScheme.surfaceContainerHighest,
                            child: Icon(
                              Icons.square_foot_rounded,
                              color: colorScheme.primary,
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  tooltip: l10n.renameTooltip,
                  onPressed: onRename,
                ),
                IconButton(
                  icon: const Icon(Icons.share_outlined),
                  tooltip: l10n.shareTooltip,
                  onPressed: onShare,
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: l10n.deleteTooltip,
                  onPressed: onDelete,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RenameMeasurementDialog extends StatefulWidget {
  const _RenameMeasurementDialog({
    required this.initialTitle,
    required this.l10n,
  });

  final String initialTitle;
  final AppLocalizations l10n;

  @override
  State<_RenameMeasurementDialog> createState() =>
      _RenameMeasurementDialogState();
}

class _RenameMeasurementDialogState extends State<_RenameMeasurementDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialTitle);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(widget.l10n.renameTitle),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(hintText: widget.l10n.renameHint),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.l10n.cancelButton),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(widget.l10n.saveButton),
        ),
      ],
    );
  }
}
