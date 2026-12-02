import 'package:flutter/foundation.dart';

import '../core/units/measurement_unit.dart';
import '../models/ar_measurement_models.dart';
import '../models/measurement_history_item.dart';
import '../services/history_storage_service.dart';
import '../services/snapshot_compositor.dart';

/// ViewModel MVVM pour l'historique, le renommage, la suppression et le partage.
class HistoryViewModel extends ChangeNotifier {
  HistoryViewModel({required this.storage});

  final HistoryStorageService storage;

  List<MeasurementHistoryItem> _items = const [];
  bool _loaded = false;

  List<MeasurementHistoryItem> get items => _items;

  Future<void> initialize() async {
    if (_loaded) return;
    _loaded = true;
    _items = await storage.loadItems();
    notifyListeners();
  }

  Future<MeasurementHistoryItem> saveCapture({
    required Uint8List? rawCameraPng,
    required List<SegmentLabel> segments,
    required MeasurementUnit unit,
    required bool isEnglish,
    required String defaultTitlePrefix,
  }) async {
    final now = DateTime.now();
    final id = now.microsecondsSinceEpoch.toString();
    final timeStr =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final title = '$defaultTitlePrefix $timeStr';

    final annotatedBytes = await SnapshotCompositor.composeAnnotatedPng(
      rawCameraPng: rawCameraPng,
      segments: segments,
      unit: unit,
      isEnglish: isEnglish,
      title: title,
    );

    final imagePath = annotatedBytes.isNotEmpty
        ? await storage.saveAnnotatedImage(id, annotatedBytes)
        : null;

    final newItem = MeasurementHistoryItem(
      id: id,
      title: title,
      createdAt: now,
      segmentMeters:
          segments.map((s) => s.distanceMeters).toList(growable: false),
      imagePath: imagePath,
    );

    _items = <MeasurementHistoryItem>[newItem, ..._items];
    notifyListeners();
    await storage.saveItems(_items);
    return newItem;
  }

  Future<void> renameItem(String id, String newTitle) async {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return;

    _items = _items
        .map((item) => item.id == id ? item.copyWith(title: trimmed) : item)
        .toList(growable: false);
    notifyListeners();
    await storage.saveItems(_items);
  }

  Future<void> deleteItem(String id) async {
    final target = _items.where((e) => e.id == id).firstOrNull;
    _items = _items.where((e) => e.id != id).toList(growable: false);
    notifyListeners();
    await storage.deleteImage(target?.imagePath);
    await storage.saveItems(_items);
  }

  String formatSummary(
    MeasurementHistoryItem item,
    MeasurementUnit unit, {
    required bool isEnglish,
  }) {
    final parts = item.segmentMeters
        .map((m) => unit.formatMeters(m, isEnglish: isEnglish))
        .join(' • ');
    final total = unit.formatMeters(item.totalMeters, isEnglish: isEnglish);
    if (item.segmentMeters.length <= 1) {
      return total;
    }
    return '$parts (${isEnglish ? "Total" : "Total"}: $total)';
  }

  Future<void> shareItem(
    MeasurementHistoryItem item,
    MeasurementUnit unit, {
    required bool isEnglish,
  }) async {
    final summary = formatSummary(item, unit, isEnglish: isEnglish);
    final text = 'Sore/AR — ${item.title}\n$summary';
    await storage.shareMeasurement(
      filePath: item.imagePath,
      text: text,
      title: item.title,
    );
  }
}
